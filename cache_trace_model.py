#!/usr/bin/env python3
"""Replay MYCPU cache JSONL traces and scan cache organizations.

Each input line is one JSON object.  Access records require ``kind`` (fetch,
load, store) and ``paddr``.  Optional fields include cycle, cached, committed,
killed, generation, refill_latency and prefetch.  Non-access records are
ignored so RTL request/outcome/retire events can share one trace file.
"""

from __future__ import annotations

import argparse
import collections
import dataclasses
import json
import math
import random
import statistics
import sys
from pathlib import Path
from typing import Deque, Dict, Iterable, Iterator, List, Optional, Sequence, Tuple


@dataclasses.dataclass(frozen=True)
class Access:
    cycle: int
    kind: str
    paddr: int
    vaddr: int = 0
    pc: int = 0
    cached: bool = True
    committed: bool = True
    killed: bool = False
    prefetch: bool = False
    refill_latency: int = 0

    @property
    def is_write(self) -> bool:
        return self.kind == "store"


@dataclasses.dataclass(frozen=True)
class Config:
    capacity: int
    ways: int
    line_size: int
    policy: str = "lru"
    victim_entries: int = 0
    l2_capacity: int = 0
    l2_ways: int = 8
    l2_policy: str = "tree-plru"
    prefetcher: str = "none"
    prefetch_insertion: str = "distant"
    dcache_prefetch_entries: int = 32
    dcache_prefetch_distance: int = 1
    l2_prefetch_latency: int = 40

    @property
    def sets(self) -> int:
        value = self.capacity // (self.ways * self.line_size)
        if value <= 0 or value & (value - 1):
            raise ValueError("set count must be a positive power of two")
        return value


@dataclasses.dataclass
class Line:
    number: int
    dirty: bool = False
    prefetched: bool = False
    used: bool = False
    rrpv: int = 2
    last_touch: int = 0
    hit_count: int = 0


class ReplacementSet:
    def __init__(self, ways: int, policy: str, rng: random.Random):
        self.ways = ways
        self.policy = policy
        self.rng = rng
        self.lines: List[Line] = []
        self.plru_bits = [0] * max(0, ways - 1)

    def find(self, number: int) -> int:
        return next((i for i, line in enumerate(self.lines) if line.number == number), -1)

    def touch(self, way: int) -> None:
        line = self.lines[way]
        line.rrpv = 0
        if self.policy == "lru":
            self.lines.append(self.lines.pop(way))
        elif self.policy == "tree-plru" and self.ways in (2, 4, 8):
            node, lo, hi = 0, 0, self.ways
            while hi - lo > 1:
                mid = (lo + hi) // 2
                if way < mid:
                    self.plru_bits[node] = 1
                    node, hi = node * 2 + 1, mid
                else:
                    self.plru_bits[node] = 0
                    node, lo = node * 2 + 2, mid

    def victim(self) -> int:
        if len(self.lines) < self.ways:
            return len(self.lines)
        if self.policy == "random":
            return self.rng.randrange(self.ways)
        if self.policy == "lru":
            return 0
        if self.policy == "tree-plru" and self.ways in (2, 4, 8):
            node, lo, hi = 0, 0, self.ways
            while hi - lo > 1:
                mid = (lo + hi) // 2
                if self.plru_bits[node] == 0:
                    node, hi = node * 2 + 1, mid
                else:
                    node, lo = node * 2 + 2, mid
            return lo
        while True:  # SRRIP/DRRIP use a 2-bit re-reference prediction value.
            for way, line in enumerate(self.lines):
                if line.rrpv == 3:
                    return way
            for line in self.lines:
                line.rrpv = min(3, line.rrpv + 1)

    def insert(self, line: Line) -> Optional[Line]:
        way = self.victim()
        evicted = None
        if way == len(self.lines):
            self.lines.append(line)
        else:
            evicted, self.lines[way] = self.lines[way], line
        if self.policy not in ("srrip", "drrip"):
            self.touch(way)
        return evicted


class Cache:
    def __init__(self, config: Config, seed: int = 1):
        self.config = config
        self.rng = random.Random(seed)
        self.sets = [ReplacementSet(config.ways, config.policy, self.rng)
                     for _ in range(config.sets)]
        self.victim: Deque[Line] = collections.deque(maxlen=config.victim_entries or None)
        self.psel = 512
        self.clock = 0
        self.hit_positions: collections.Counter[int] = collections.Counter()
        self.eviction_ages: List[int] = []
        self.dead_evictions = 0
        self.prefetch_evictions = 0
        self.useless_prefetch_evictions = 0
        self.scan_pollution = 0
        self.previous_dead_eviction: Optional[int] = None

    def insertion_rrpv(self, set_index: int, prefetch: bool) -> int:
        if prefetch and self.config.prefetch_insertion == "distant":
            return 3
        if self.config.policy == "srrip":
            return 2
        if self.config.policy != "drrip":
            return 2
        leader = set_index & 31
        use_brrip = leader == 1 or (leader not in (0, 1) and self.psel >= 512)
        if leader == 0:
            self.psel = min(1023, self.psel + 1)
        elif leader == 1:
            self.psel = max(0, self.psel - 1)
        return 3 if use_brrip and self.rng.randrange(32) else 2

    def record_eviction(self, line: Line) -> None:
        self.eviction_ages.append(self.clock - line.last_touch)
        dead = line.hit_count == 0
        self.dead_evictions += int(dead)
        self.prefetch_evictions += int(line.prefetched)
        self.useless_prefetch_evictions += int(line.prefetched and not line.used)
        if dead and self.previous_dead_eviction is not None:
            self.scan_pollution += int(abs(line.number - self.previous_dead_eviction) == 1)
        self.previous_dead_eviction = line.number if dead else None

    def access(self, line_no: int, write: bool = False, prefetch: bool = False) -> Tuple[bool, Optional[Line], bool]:
        self.clock += 1
        set_index = line_no % self.config.sets
        cache_set = self.sets[set_index]
        way = cache_set.find(line_no)
        if way >= 0:
            line = cache_set.lines[way]
            line.dirty |= write
            if not prefetch:
                line.used = True
            line.hit_count += 1
            line.last_touch = self.clock
            self.hit_positions[way] += 1
            cache_set.touch(way)
            return True, None, False

        victim_hit = False
        if self.config.victim_entries:
            victim_way = next((i for i, line in enumerate(self.victim) if line.number == line_no), -1)
            if victim_way >= 0:
                incoming = self.victim[victim_way]
                del self.victim[victim_way]
                incoming.dirty |= write
                incoming.used |= not prefetch
                incoming.rrpv = 0
                incoming.hit_count += 1
                incoming.last_touch = self.clock
                evicted = cache_set.insert(incoming)
                if evicted is not None:
                    self.victim.append(evicted)
                return True, evicted, True

        new_line = Line(line_no, dirty=write, prefetched=prefetch, used=not prefetch,
                        rrpv=self.insertion_rrpv(set_index, prefetch),
                        last_touch=self.clock)
        evicted = cache_set.insert(new_line)
        if evicted is not None:
            self.record_eviction(evicted)
        if evicted is not None and self.config.victim_entries:
            if len(self.victim) == self.victim.maxlen:
                self.victim.popleft()
            self.victim.append(evicted)
        return False, evicted, victim_hit


def parse_int(value: object) -> int:
    if isinstance(value, int):
        return value
    if isinstance(value, str):
        return int(value, 0)
    return 0


def read_trace(paths: Sequence[Path]) -> Iterator[Access]:
    cycle_fallback = 0
    for path in paths:
        stream = sys.stdin if str(path) == "-" else path.open(encoding="utf-8")
        try:
            for line_number, raw in enumerate(stream, 1):
                raw = raw.strip()
                if not raw or raw.startswith("#"):
                    continue
                record = json.loads(raw)
                if record.get("event", "access") not in ("access", "complete"):
                    continue
                kind = str(record.get("kind", "")).strip()
                if kind not in ("fetch", "load", "store") or "paddr" not in record:
                    continue
                cycle_fallback += 1
                yield Access(
                    cycle=parse_int(record.get("cycle", cycle_fallback)), kind=kind,
                    paddr=parse_int(record["paddr"]), vaddr=parse_int(record.get("vaddr", 0)),
                    pc=parse_int(record.get("pc", 0)), cached=bool(record.get("cached", True)),
                    committed=bool(record.get("committed", True)), killed=bool(record.get("killed", False)),
                    prefetch=bool(record.get("prefetch", False)),
                    refill_latency=parse_int(record.get("refill_latency", 0)))
        except (ValueError, json.JSONDecodeError) as error:
            raise ValueError(f"{path}:{line_number}: {error}") from error
        finally:
            if stream is not sys.stdin:
                stream.close()


def reuse_distances(lines: Sequence[int]) -> List[int]:
    """Return exact distinct-line reuse distances in O(n log n) time."""
    result: List[int] = []
    last: Dict[int, int] = {}
    tree = [0] * (len(lines) + 1)

    def add(position: int, delta: int) -> None:
        index = position + 1
        while index < len(tree):
            tree[index] += delta
            index += index & -index

    def prefix(end: int) -> int:
        total = 0
        while end > 0:
            total += tree[end]
            end -= end & -end
        return total

    for position, line in enumerate(lines):
        if line in last:
            previous = last[line]
            result.append(prefix(position) - prefix(previous + 1))
            add(previous, -1)
        add(position, 1)
        last[line] = position
    return result


def percentile(values: Sequence[int], fraction: float) -> float:
    if not values:
        return 0.0
    ordered = sorted(values)
    return float(ordered[min(len(ordered) - 1, math.ceil(len(ordered) * fraction) - 1)])


def run_model(accesses: Sequence[Access], config: Config) -> Dict[str, object]:
    l1 = Cache(config)
    l2_config = Config(config.l2_capacity, config.l2_ways, config.line_size,
                       config.l2_policy,
                       prefetch_insertion=config.prefetch_insertion) \
        if config.l2_capacity else None
    l2 = Cache(l2_config, seed=2) if l2_config else None
    replacement_shadow_config = dataclasses.replace(config, policy="lru", victim_entries=0,
                                                    l2_capacity=0, prefetcher="none")
    replacement_shadow = Cache(replacement_shadow_config, seed=4)
    l2_replacement_shadow = Cache(dataclasses.replace(l2_config, policy="lru"), seed=5) \
        if l2_config and l2_config.policy != "lru" else None
    shadow_config = Config(config.capacity, config.capacity // config.line_size, config.line_size, "lru")
    shadow = Cache(shadow_config, seed=3)
    seen: set[int] = set()
    demand_lines: List[int] = []
    words: Dict[int, set[int]] = collections.defaultdict(set)
    strides: collections.Counter[int] = collections.Counter()
    previous_by_pc: Dict[Tuple[str, int], int] = {}
    previous_fetch_line: Optional[int] = None
    sequential_fetch_transitions = 0
    dcache_stride_table: List[Optional[Dict[str, int]]] = [
        None for _ in range(config.dcache_prefetch_entries)
    ]
    dcache_stream_table: List[Optional[Dict[str, int]]] = [None] * 4
    dcache_stream_clock = 0
    active_misses: List[int] = []
    mlp_samples: List[int] = []
    stats: collections.Counter[str] = collections.Counter()
    pending_l2_prefetches: Dict[int, int] = {}

    def complete_l2_prefetch(line_no: int) -> None:
        if l2 is None:
            return
        _, evicted, _ = l2.access(line_no, write=False, prefetch=True)
        if l2_replacement_shadow is not None:
            l2_replacement_shadow.access(line_no, write=False, prefetch=True)
        if evicted is not None:
            stats["l2_dirty_evictions"] += int(evicted.dirty)
            stats["l2_prefetch_demand_evictions"] += int(not evicted.prefetched)

    def drain_l2_prefetches(cycle: int) -> None:
        ready = [line_no for line_no, done in pending_l2_prefetches.items()
                 if done <= cycle]
        for line_no in ready:
            complete_l2_prefetch(line_no)
            del pending_l2_prefetches[line_no]

    def issue_l2_prefetch(line_no: int, cycle: int) -> None:
        if l2 is None:
            stats["l2_prefetch_no_l2_drops"] += 1
            return
        if line_no < 0:
            stats["l2_prefetch_invalid_drops"] += 1
            return
        stats["l2_prefetch_accesses"] += 1
        cache_set = l2.sets[line_no % l2.config.sets]
        if cache_set.find(line_no) >= 0:
            stats["l2_prefetch_duplicate_hits"] += 1
            return
        if line_no in pending_l2_prefetches:
            stats["l2_prefetch_duplicate_pending"] += 1
            return
        if pending_l2_prefetches:
            stats["l2_prefetch_busy_throttles"] += 1
            return
        stats["l2_prefetch_misses"] += 1
        pending_l2_prefetches[line_no] = cycle + config.l2_prefetch_latency

    def issue_data_l2_prefetch(target_address: int, source_address: int,
                               cycle: int) -> None:
        if target_address < 0:
            stats["l2_prefetch_invalid_drops"] += 1
            return
        if target_address // 4096 != source_address // 4096:
            stats["l2_prefetch_page_blocks"] += 1
            return
        issue_l2_prefetch(target_address // config.line_size, cycle)

    def train_pc_stride(access: Access) -> None:
        stats["dcache_prefetch_train_accesses"] += 1
        index = (access.pc >> 2) % config.dcache_prefetch_entries
        entry = dcache_stride_table[index]
        if entry is None or entry["pc"] != access.pc:
            stats["dcache_prefetch_table_conflicts"] += int(entry is not None)
            dcache_stride_table[index] = {
                "pc": access.pc, "last_address": access.paddr,
                "stride": 0, "confidence": 0,
            }
            return

        stride = access.paddr - entry["last_address"]
        if stride != 0 and stride == entry["stride"]:
            entry["confidence"] = min(3, entry["confidence"] + 1)
        elif stride != 0:
            entry["stride"] = stride
            entry["confidence"] = 1
        else:
            entry["confidence"] = max(0, entry["confidence"] - 1)
            stats["dcache_prefetch_zero_stride"] += 1
        entry["last_address"] = access.paddr

        if entry["stride"] != 0 and entry["confidence"] >= 2:
            stats["dcache_prefetch_confident"] += 1
            target = access.paddr + entry["stride"] * config.dcache_prefetch_distance
            issue_data_l2_prefetch(target, access.paddr, access.cycle)

    def train_small_stream(access: Access) -> None:
        nonlocal dcache_stream_clock
        dcache_stream_clock += 1
        stats["dcache_prefetch_train_accesses"] += 1
        line_no = access.paddr // config.line_size

        same_line = next((entry for entry in dcache_stream_table
                          if entry is not None and entry["last_line"] == line_no), None)
        if same_line is not None:
            same_line["last_touch"] = dcache_stream_clock
            stats["dcache_prefetch_same_line_train"] += 1
            return

        match = next((entry for entry in dcache_stream_table
                      if entry is not None
                      and ((entry["direction"] != 0
                            and line_no == entry["last_line"] + entry["direction"])
                           or (entry["direction"] == 0
                               and abs(line_no - entry["last_line"]) == 1))), None)
        if match is not None:
            direction = line_no - match["last_line"]
            if match["direction"] == direction:
                match["confidence"] = min(3, match["confidence"] + 1)
            else:
                match["direction"] = direction
                match["confidence"] = 1
            match["last_line"] = line_no
            match["last_touch"] = dcache_stream_clock
            if match["confidence"] >= 2:
                stats["dcache_prefetch_confident"] += 1
                target_line = line_no + direction * config.dcache_prefetch_distance
                issue_data_l2_prefetch(target_line * config.line_size,
                                       access.paddr, access.cycle)
            return

        replace = next((i for i, entry in enumerate(dcache_stream_table)
                        if entry is None), None)
        if replace is None:
            replace = min(range(len(dcache_stream_table)),
                          key=lambda i: dcache_stream_table[i]["last_touch"])
            stats["dcache_prefetch_table_conflicts"] += 1
        dcache_stream_table[replace] = {
            "last_line": line_no, "direction": 0, "confidence": 0,
            "last_touch": dcache_stream_clock,
        }

    def issue(line_no: int, write: bool, is_prefetch: bool, cycle: int, latency: int) -> None:
        cache_set_before = l1.sets[line_no % config.sets]
        way_before = cache_set_before.find(line_no)
        unused_prefetch_hit = (way_before >= 0
                               and cache_set_before.lines[way_before].prefetched
                               and not cache_set_before.lines[way_before].used)
        replacement_hit, _, _ = replacement_shadow.access(line_no, write, is_prefetch)
        hit, evicted, victim_hit = l1.access(line_no, write, is_prefetch)
        key = "prefetch" if is_prefetch else "demand"
        stats[f"{key}_accesses"] += 1
        stats[f"{key}_hits" if hit else f"{key}_misses"] += 1
        stats["victim_hits"] += int(victim_hit)
        stats["replacement_regret_misses"] += int(not hit and replacement_hit)
        stats["replacement_advantage_hits"] += int(hit and not replacement_hit)
        if evicted is not None:
            stats["writebacks"] += int(evicted.dirty)
            stats["pollution_evictions"] += int(evicted.prefetched and not evicted.used)
        if hit and not is_prefetch:
            stats["useful_prefetches"] += int(unused_prefetch_hit)
        if not hit and l2 is not None:
            if line_no in pending_l2_prefetches:
                stats["l2_prefetch_late"] += 1
                del pending_l2_prefetches[line_no]
            if evicted is not None and evicted.dirty:
                if l2_replacement_shadow is not None:
                    l2_replacement_shadow.access(evicted.number, write=True)
                _, l2_evicted, _ = l2.access(evicted.number, write=True)
                stats["l2_writeback_accesses"] += 1
                stats["l2_dirty_evictions"] += int(l2_evicted is not None and l2_evicted.dirty)
            l2_replacement_hit = False
            l2_set_before = l2.sets[line_no % l2.config.sets]
            l2_way_before = l2_set_before.find(line_no)
            unused_l2_prefetch_hit = (l2_way_before >= 0
                                      and l2_set_before.lines[l2_way_before].prefetched
                                      and not l2_set_before.lines[l2_way_before].used)
            if l2_replacement_shadow is not None:
                l2_replacement_hit, _, _ = l2_replacement_shadow.access(
                    line_no, write=False, prefetch=is_prefetch)
            l2_hit, l2_evicted, _ = l2.access(line_no, write=False, prefetch=is_prefetch)
            stats["l2_accesses"] += 1
            stats["l2_hits"] += int(l2_hit)
            stats["l2_useful_prefetches"] += int(l2_hit and unused_l2_prefetch_hit)
            stats["l2_misses"] += int(not l2_hit)
            stats["l2_dirty_evictions"] += int(l2_evicted is not None and l2_evicted.dirty)
            stats["l2_replacement_regret_misses"] += int(not l2_hit and l2_replacement_hit)
            stats["l2_replacement_advantage_hits"] += int(
                l2_hit and l2_replacement_shadow is not None and not l2_replacement_hit)
        if not hit and not is_prefetch:
            shadow_hit, _, _ = shadow.access(line_no, write=False)
            if line_no not in seen:
                stats["compulsory_misses"] += 1
            elif shadow_hit:
                stats["conflict_misses"] += 1
            else:
                stats["capacity_misses"] += 1
            seen.add(line_no)
            done = cycle + max(1, latency)
            active_misses[:] = [end for end in active_misses if end > cycle]
            active_misses.append(done)
            mlp_samples.append(len(active_misses))
        elif not is_prefetch:
            shadow.access(line_no, write=False)

    for access in accesses:
        if not access.cached:
            stats["ignored_accesses"] += 1
            continue
        line_no = access.paddr // config.line_size
        drain_l2_prefetches(access.cycle)
        if access.killed or not access.committed:
            # A killed cached fill is architecturally invisible but may still
            # install its line, exactly as the RTL request-identity contract allows.
            l1.access(line_no, write=False, prefetch=False)
            stats["ignored_accesses"] += 1
            continue
        word = (access.paddr % config.line_size) // 4
        words[line_no].add(word)
        demand_lines.append(line_no)
        stride_key = (access.kind, access.pc)
        if stride_key in previous_by_pc:
            strides[access.paddr - previous_by_pc[stride_key]] += 1
        previous_by_pc[stride_key] = access.paddr
        issue(line_no, access.is_write, access.prefetch, access.cycle, access.refill_latency)
        if not access.prefetch and config.prefetcher == "stream":
            issue(line_no + 1, False, True, access.cycle, access.refill_latency)
        elif not access.prefetch and config.prefetcher == "stride":
            stride = strides.most_common(1)[0][0] if strides else 0
            if stride and stride % config.line_size == 0:
                issue(line_no + stride // config.line_size, False, True, access.cycle, access.refill_latency)
        elif (not access.prefetch and config.prefetcher == "icache-next-line-l2"
              and access.kind == "fetch"):
            if previous_fetch_line is not None and line_no != previous_fetch_line:
                if line_no == previous_fetch_line + 1:
                    sequential_fetch_transitions += 1
                else:
                    sequential_fetch_transitions = 0
                if sequential_fetch_transitions >= 2:
                    next_line = line_no + 1
                    if (line_no * config.line_size) // 4096 == \
                            (next_line * config.line_size) // 4096:
                        issue_l2_prefetch(next_line, access.cycle)
                    else:
                        stats["l2_prefetch_page_blocks"] += 1
            previous_fetch_line = line_no
        elif (not access.prefetch and config.prefetcher == "dcache-next-line-l2"
              and access.kind == "load"):
            issue_data_l2_prefetch((line_no + 1) * config.line_size,
                                   access.paddr, access.cycle)
        elif (not access.prefetch and config.prefetcher == "dcache-pc-stride-l2"
              and access.kind == "load"):
            train_pc_stride(access)
        elif (not access.prefetch and config.prefetcher == "dcache-stream-l2"
              and access.kind == "load"):
            train_small_stream(access)
        elif (not access.prefetch
              and config.prefetcher.startswith("dcache-")
              and access.kind == "store"):
            stats["dcache_prefetch_store_ignored"] += 1

    distances = reuse_distances(demand_lines)
    demand = stats["demand_accesses"]
    misses = stats["demand_misses"]
    prefetches = stats["prefetch_accesses"]
    useful = stats["useful_prefetches"]
    l2_prefetches = stats["l2_prefetch_misses"]
    l2_useful_prefetches = stats["l2_useful_prefetches"]
    l2_accesses = stats["l2_accesses"]
    l2_misses = stats["l2_misses"]
    l2_unused_prefetch_resident = sum(
        int(line.prefetched and not line.used)
        for cache_set in l2.sets for line in cache_set.lines
    ) if l2 else 0
    l1_miss_rate = misses / demand if demand else 0.0
    l2_local = l2_misses / l2_accesses if l2_accesses else 0.0
    l2_global = l2_misses / demand if demand else 0.0
    memory_penalty = 40.0
    l2_hit_time = 8.0
    amat = 1.0 + l1_miss_rate * ((l2_hit_time + l2_local * memory_penalty) if l2 else memory_penalty)
    return {
        "config": dataclasses.asdict(config), "sets": config.sets,
        "accesses": demand, "hits": stats["demand_hits"], "misses": misses,
        "miss_rate": l1_miss_rate, "compulsory_misses": stats["compulsory_misses"],
        "capacity_misses": stats["capacity_misses"], "conflict_misses": stats["conflict_misses"],
        "pollution_misses_upper_bound": stats["pollution_evictions"],
        "writebacks": stats["writebacks"], "victim_cache_theoretical_hits": stats["victim_hits"],
        "mean_words_used_per_line": statistics.fmean(map(len, words.values())) if words else 0.0,
        "reuse_distance_mean": statistics.fmean(distances) if distances else 0.0,
        "reuse_distance_p95": percentile(distances, 0.95), "stride_distribution": strides.most_common(16),
        "simultaneous_miss_potential": max(mlp_samples, default=0),
        "mlp_mean_at_miss": statistics.fmean(mlp_samples) if mlp_samples else 0.0,
        "prefetch_coverage": useful / misses if misses else 0.0,
        "prefetch_accuracy": useful / prefetches if prefetches else 0.0,
        "prefetch_timeliness": useful,
        "l2_local_miss_rate": l2_local, "l2_global_miss_rate": l2_global,
        "l2_accesses": l2_accesses, "l2_hits": stats["l2_hits"],
        "l2_misses": l2_misses, "l2_writeback_accesses": stats["l2_writeback_accesses"],
        "l2_dirty_evictions": stats["l2_dirty_evictions"],
        "hit_position": dict(sorted(l1.hit_positions.items())),
        "eviction_reuse_age_mean": (statistics.fmean(l1.eviction_ages)
                                     if l1.eviction_ages else 0.0),
        "eviction_reuse_age_p95": percentile(l1.eviction_ages, 0.95),
        "dead_evictions": l1.dead_evictions, "scan_pollution": l1.scan_pollution,
        "prefetch_evictions": l1.prefetch_evictions,
        "replacement_regret_misses": stats["replacement_regret_misses"],
        "replacement_advantage_hits": stats["replacement_advantage_hits"],
        "l2_hit_position": dict(sorted(l2.hit_positions.items())) if l2 else {},
        "l2_dead_evictions": l2.dead_evictions if l2 else 0,
        "l2_scan_pollution": l2.scan_pollution if l2 else 0,
        "l2_prefetch_evictions": l2.prefetch_evictions if l2 else 0,
        "l2_replacement_regret_misses": stats["l2_replacement_regret_misses"],
        "l2_replacement_advantage_hits": stats["l2_replacement_advantage_hits"],
        "l2_prefetch_accesses": stats["l2_prefetch_accesses"],
        "l2_prefetch_misses": l2_prefetches,
        "l2_prefetch_duplicate_hits": stats["l2_prefetch_duplicate_hits"],
        "l2_prefetch_duplicate_pending": stats["l2_prefetch_duplicate_pending"],
        "l2_prefetch_busy_throttles": stats["l2_prefetch_busy_throttles"],
        "l2_prefetch_late": stats["l2_prefetch_late"],
        "l2_prefetch_outstanding_at_end": len(pending_l2_prefetches),
        "l2_prefetch_useful": l2_useful_prefetches,
        "l2_prefetch_coverage": l2_useful_prefetches / misses if misses else 0.0,
        "l2_prefetch_accuracy": l2_useful_prefetches / l2_prefetches if l2_prefetches else 0.0,
        "l2_prefetch_demand_evictions": stats["l2_prefetch_demand_evictions"],
        "l2_prefetch_useless_evictions": l2.useless_prefetch_evictions if l2 else 0,
        "l2_prefetch_unused_resident": l2_unused_prefetch_resident,
        "l2_prefetch_useless": ((l2.useless_prefetch_evictions if l2 else 0)
                                 + l2_unused_prefetch_resident),
        "l2_prefetch_page_blocks": stats["l2_prefetch_page_blocks"],
        "l2_prefetch_invalid_drops": stats["l2_prefetch_invalid_drops"],
        "l2_prefetch_no_l2_drops": stats["l2_prefetch_no_l2_drops"],
        "l2_prefetch_dropped": (stats["l2_prefetch_busy_throttles"]
                                 + stats["l2_prefetch_page_blocks"]
                                 + stats["l2_prefetch_invalid_drops"]
                                 + stats["l2_prefetch_no_l2_drops"]),
        "l2_prefetch_redundant": (stats["l2_prefetch_duplicate_hits"]
                                   + stats["l2_prefetch_duplicate_pending"]),
        "l2_prefetch_demand_blocked": 0,
        "l2_prefetch_bandwidth_lines": l2_prefetches,
        "l2_prefetch_memory_coverage": (l2_useful_prefetches
                                         / (l2_misses + l2_useful_prefetches)
                                         if l2_misses + l2_useful_prefetches else 0.0),
        "dcache_prefetch_train_accesses": stats["dcache_prefetch_train_accesses"],
        "dcache_prefetch_confident": stats["dcache_prefetch_confident"],
        "dcache_prefetch_table_conflicts": stats["dcache_prefetch_table_conflicts"],
        "dcache_prefetch_zero_stride": stats["dcache_prefetch_zero_stride"],
        "dcache_prefetch_same_line_train": stats["dcache_prefetch_same_line_train"],
        "dcache_prefetch_store_ignored": stats["dcache_prefetch_store_ignored"],
        "theoretical_amat_cycles": amat, "ignored_accesses": stats["ignored_accesses"],
    }


def scan_configs() -> Iterator[Config]:
    for capacity in (8, 16, 32, 64):
        for ways in (2, 4, 8):
            for line_size in (16, 32, 64):
                for policy in ("random", "lru", "tree-plru", "srrip", "drrip"):
                    yield Config(capacity * 1024, ways, line_size, policy)


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trace", nargs="+", type=Path)
    parser.add_argument("--scan", action="store_true", help="scan standard L1 geometry/policy matrix")
    parser.add_argument("--capacity-kib", type=int, default=8)
    parser.add_argument("--ways", type=int, default=2)
    parser.add_argument("--line-size", type=int, default=16)
    parser.add_argument("--policy", choices=("random", "lru", "tree-plru", "srrip", "drrip"), default="lru")
    parser.add_argument("--victim-entries", type=int, choices=(0, 4, 8), default=0)
    parser.add_argument("--l2-kib", type=int, choices=(0, 64, 128, 256), default=0)
    parser.add_argument("--l2-ways", type=int, choices=(4, 8), default=4)
    parser.add_argument("--l2-policy", choices=("lru", "tree-plru", "srrip", "drrip"),
                        default="tree-plru")
    parser.add_argument("--prefetcher",
                        choices=("none", "stream", "stride", "icache-next-line-l2",
                                 "dcache-next-line-l2", "dcache-pc-stride-l2",
                                 "dcache-stream-l2"),
                        default="none")
    parser.add_argument("--prefetch-insertion", choices=("normal", "distant"), default="distant")
    parser.add_argument("--dcache-prefetch-entries", type=int, choices=(16, 32, 64), default=32)
    parser.add_argument("--dcache-prefetch-distance", type=int, choices=(1, 2, 4, 8), default=1)
    parser.add_argument("--l2-prefetch-latency", type=int, default=40)
    args = parser.parse_args(argv)
    accesses = list(read_trace(args.trace))
    configs = scan_configs() if args.scan else (Config(
        args.capacity_kib * 1024, args.ways, args.line_size, args.policy,
        args.victim_entries, args.l2_kib * 1024, args.l2_ways,
        args.l2_policy, args.prefetcher, args.prefetch_insertion,
        args.dcache_prefetch_entries, args.dcache_prefetch_distance,
        args.l2_prefetch_latency),)
    results = [run_model(accesses, config) for config in configs]
    json.dump(results if args.scan else results[0], sys.stdout, indent=2, sort_keys=True)
    print()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
