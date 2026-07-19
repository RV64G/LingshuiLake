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


class ReplacementSet:
    def __init__(self, ways: int, policy: str, rng: random.Random):
        self.ways = ways
        self.policy = policy
        self.rng = rng
        self.lines: List[Line] = []
        self.plru_bits = [0] * max(0, ways - 1)
        self.psel = 512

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

    def insert(self, line: Line, set_index: int) -> Optional[Line]:
        way = self.victim()
        evicted = None
        if way == len(self.lines):
            self.lines.append(line)
        else:
            evicted, self.lines[way] = self.lines[way], line
        if self.policy in ("srrip", "drrip"):
            line.rrpv = 2
            if self.policy == "drrip":
                leader = set_index & 31
                use_bip = leader == 1 or (leader not in (0, 1) and self.psel >= 512)
                if leader == 0:
                    self.psel = min(1023, self.psel + 1)
                elif leader == 1:
                    self.psel = max(0, self.psel - 1)
                if use_bip and self.rng.randrange(32):
                    line.rrpv = 3
        self.touch(way)
        return evicted


class Cache:
    def __init__(self, config: Config, seed: int = 1):
        self.config = config
        rng = random.Random(seed)
        self.sets = [ReplacementSet(config.ways, config.policy, rng) for _ in range(config.sets)]
        self.victim: Deque[Line] = collections.deque(maxlen=config.victim_entries or None)

    def access(self, line_no: int, write: bool = False, prefetch: bool = False) -> Tuple[bool, Optional[Line], bool]:
        set_index = line_no % self.config.sets
        cache_set = self.sets[set_index]
        way = cache_set.find(line_no)
        if way >= 0:
            line = cache_set.lines[way]
            line.dirty |= write
            if not prefetch:
                line.used = True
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
                evicted = cache_set.insert(incoming, set_index)
                if evicted is not None:
                    self.victim.append(evicted)
                return True, evicted, True

        new_line = Line(line_no, dirty=write, prefetched=prefetch, used=not prefetch)
        evicted = cache_set.insert(new_line, set_index)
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
                       config.l2_policy) if config.l2_capacity else None
    l2 = Cache(l2_config, seed=2) if l2_config else None
    shadow_config = Config(config.capacity, config.capacity // config.line_size, config.line_size, "lru")
    shadow = Cache(shadow_config, seed=3)
    seen: set[int] = set()
    demand_lines: List[int] = []
    words: Dict[int, set[int]] = collections.defaultdict(set)
    strides: collections.Counter[int] = collections.Counter()
    previous_by_pc: Dict[Tuple[str, int], int] = {}
    active_misses: List[int] = []
    mlp_samples: List[int] = []
    stats: collections.Counter[str] = collections.Counter()

    def issue(line_no: int, write: bool, is_prefetch: bool, cycle: int, latency: int) -> None:
        cache_set_before = l1.sets[line_no % config.sets]
        way_before = cache_set_before.find(line_no)
        unused_prefetch_hit = (way_before >= 0
                               and cache_set_before.lines[way_before].prefetched
                               and not cache_set_before.lines[way_before].used)
        hit, evicted, victim_hit = l1.access(line_no, write, is_prefetch)
        key = "prefetch" if is_prefetch else "demand"
        stats[f"{key}_accesses"] += 1
        stats[f"{key}_hits" if hit else f"{key}_misses"] += 1
        stats["victim_hits"] += int(victim_hit)
        if evicted is not None:
            stats["writebacks"] += int(evicted.dirty)
            stats["pollution_evictions"] += int(evicted.prefetched and not evicted.used)
        if hit and not is_prefetch:
            stats["useful_prefetches"] += int(unused_prefetch_hit)
        if not hit and l2 is not None:
            if evicted is not None and evicted.dirty:
                _, l2_evicted, _ = l2.access(evicted.number, write=True)
                stats["l2_writeback_accesses"] += 1
                stats["l2_dirty_evictions"] += int(l2_evicted is not None and l2_evicted.dirty)
            l2_hit, l2_evicted, _ = l2.access(line_no, write=False, prefetch=is_prefetch)
            stats["l2_accesses"] += 1
            stats["l2_hits"] += int(l2_hit)
            stats["l2_misses"] += int(not l2_hit)
            stats["l2_dirty_evictions"] += int(l2_evicted is not None and l2_evicted.dirty)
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

    distances = reuse_distances(demand_lines)
    demand = stats["demand_accesses"]
    misses = stats["demand_misses"]
    prefetches = stats["prefetch_accesses"]
    useful = stats["useful_prefetches"]
    l2_accesses = stats["l2_accesses"]
    l2_misses = stats["l2_misses"]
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
    parser.add_argument("--prefetcher", choices=("none", "stream", "stride"), default="none")
    args = parser.parse_args(argv)
    accesses = list(read_trace(args.trace))
    configs = scan_configs() if args.scan else (Config(
        args.capacity_kib * 1024, args.ways, args.line_size, args.policy,
        args.victim_entries, args.l2_kib * 1024, args.l2_ways,
        args.l2_policy, args.prefetcher),)
    results = [run_model(accesses, config) for config in configs]
    json.dump(results if args.scan else results[0], sys.stdout, indent=2, sort_keys=True)
    print()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
