import unittest

from cache_trace_model import Access, Cache, Config, reuse_distances, run_model


class CacheTraceModelTest(unittest.TestCase):
    def test_reuse_distance_counts_distinct_intervening_lines(self):
        self.assertEqual(reuse_distances([1, 2, 3, 2, 4, 1, 1]), [1, 3, 0])

    def test_compulsory_conflict_and_capacity_partition_all_misses(self):
        cfg = Config(capacity=64, ways=2, line_size=16, policy="lru")
        addresses = [0x000, 0x020, 0x040, 0x000, 0x010, 0x030, 0x050, 0x010]
        result = run_model([Access(i, "load", address) for i, address in enumerate(addresses)], cfg)
        classified = result["compulsory_misses"] + result["conflict_misses"] + result["capacity_misses"]
        self.assertEqual(result["misses"], classified)
        self.assertGreater(result["conflict_misses"], 0)

    def test_dirty_eviction_and_victim_hit(self):
        cfg = Config(capacity=32, ways=2, line_size=16, policy="lru", victim_entries=4)
        cache = Cache(cfg)
        self.assertFalse(cache.access(0, write=True)[0])
        self.assertFalse(cache.access(1)[0])
        self.assertFalse(cache.access(2)[0])
        hit, _, victim_hit = cache.access(0)
        self.assertTrue(hit)
        self.assertTrue(victim_hit)

    def test_prefetch_and_l2_metrics_are_bounded(self):
        cfg = Config(128, 2, 16, "srrip", l2_capacity=1024, prefetcher="stream")
        trace = [Access(i * 10, "load", i * 16, pc=0x1000, refill_latency=20) for i in range(16)]
        result = run_model(trace, cfg)
        self.assertGreater(result["prefetch_accuracy"], 0.0)
        self.assertLessEqual(result["prefetch_accuracy"], 1.0)
        self.assertLessEqual(result["l2_local_miss_rate"], 1.0)
        no_prefetch = run_model(trace, Config(128, 2, 16, "srrip", l2_capacity=1024))
        self.assertGreaterEqual(no_prefetch["simultaneous_miss_potential"], 2)

    def test_dirty_l1_eviction_writes_back_to_l2(self):
        cfg = Config(32, 2, 16, "lru", l2_capacity=64, l2_ways=4,
                     l2_policy="tree-plru")
        trace = [Access(0, "store", 0x000), Access(1, "load", 0x010),
                 Access(2, "load", 0x020)]
        result = run_model(trace, cfg)
        self.assertEqual(result["l2_writeback_accesses"], 1)
        self.assertEqual(result["l2_dirty_evictions"], 0)
        self.assertEqual(result["config"]["l2_policy"], "tree-plru")

    def test_all_replacement_policies_run(self):
        trace = [Access(i, "store" if i % 3 == 0 else "load", (i * 48) & 0x3ff) for i in range(100)]
        for policy in ("random", "lru", "tree-plru", "srrip", "drrip"):
            with self.subTest(policy=policy):
                result = run_model(trace, Config(256, 4, 16, policy))
                self.assertEqual(result["accesses"], len(trace))

    def test_srrip_preserves_insertion_rrpv_until_hit(self):
        cache = Cache(Config(256, 4, 16, "srrip"))
        for line in (0, 4, 8, 12):
            cache.access(line)
        self.assertEqual([line.rrpv for line in cache.sets[0].lines], [2, 2, 2, 2])
        cache.access(0)
        self.assertEqual(cache.sets[0].lines[0].rrpv, 0)

    def test_drrip_uses_one_global_psel(self):
        cache = Cache(Config(2048, 4, 16, "drrip"))
        cache.access(0)
        self.assertEqual(cache.psel, 513)
        cache.access(1)
        self.assertEqual(cache.psel, 512)

    def test_replacement_statistics_are_reported(self):
        trace = [Access(i, "load", address)
                 for i, address in enumerate((0, 64, 128, 192, 0, 256, 320))]
        result = run_model(trace, Config(256, 4, 16, "srrip"))
        self.assertTrue(result["hit_position"])
        self.assertGreater(result["dead_evictions"], 0)
        self.assertIn("replacement_regret_misses", result)

    def test_prefetch_uses_distant_rrip_insertion(self):
        cache = Cache(Config(256, 4, 16, "srrip", prefetch_insertion="distant"))
        cache.access(0, prefetch=True)
        self.assertEqual(cache.sets[0].lines[0].rrpv, 3)

    def test_stable_instruction_stream_prefetches_only_into_l2(self):
        trace = [Access(i * 100, "fetch", i * 16) for i in range(4)]
        cfg = Config(32, 2, 16, "lru", l2_capacity=256, l2_ways=4,
                     prefetcher="icache-next-line-l2")
        result = run_model(trace, cfg)
        self.assertEqual(result["l2_prefetch_accesses"], 2)
        self.assertEqual(result["l2_prefetch_useful"], 1)
        self.assertEqual(result["l2_prefetch_page_blocks"], 0)

    def test_instruction_prefetch_does_not_cross_page(self):
        trace = [Access(i, "fetch", line * 16)
                 for i, line in enumerate((253, 254, 255))]
        cfg = Config(32, 2, 16, "lru", l2_capacity=256, l2_ways=4,
                     prefetcher="icache-next-line-l2")
        result = run_model(trace, cfg)
        self.assertEqual(result["l2_prefetch_accesses"], 0)
        self.assertEqual(result["l2_prefetch_page_blocks"], 1)

    def test_pc_stride_prefetch_trains_on_committed_load_pc(self):
        trace = [Access(i * 100, "load", i * 32, pc=0x1000,
                        refill_latency=20) for i in range(5)]
        cfg = Config(64, 2, 16, "lru", l2_capacity=512, l2_ways=4,
                     prefetcher="dcache-pc-stride-l2")
        result = run_model(trace, cfg)
        self.assertEqual(result["dcache_prefetch_train_accesses"], 5)
        self.assertGreater(result["dcache_prefetch_confident"], 0)
        self.assertGreater(result["l2_prefetch_misses"], 0)
        self.assertGreater(result["l2_prefetch_useful"], 0)

    def test_pc_stride_reports_late_prefetch_at_fixed_l2_latency(self):
        trace = [Access(i * 10, "load", i * 32, pc=0x1000)
                 for i in range(4)]
        cfg = Config(64, 2, 16, "lru", l2_capacity=512, l2_ways=4,
                     prefetcher="dcache-pc-stride-l2",
                     l2_prefetch_latency=40)
        result = run_model(trace, cfg)
        self.assertEqual(result["l2_prefetch_late"], 1)
        self.assertEqual(result["l2_prefetch_useful"], 0)

    def test_pc_stride_does_not_mix_different_pcs(self):
        trace = [Access(i * 100, "load", i * 32,
                        pc=0x1000 if i % 2 == 0 else 0x2004)
                 for i in range(4)]
        cfg = Config(64, 2, 16, "lru", l2_capacity=512, l2_ways=4,
                     prefetcher="dcache-pc-stride-l2")
        result = run_model(trace, cfg)
        self.assertEqual(result["l2_prefetch_accesses"], 0)

    def test_data_prefetch_ignores_store_uncached_and_wrong_path(self):
        trace = [
            Access(0, "store", 0x00, pc=0x1000),
            Access(1, "load", 0x20, pc=0x1000, cached=False),
            Access(2, "load", 0x40, pc=0x1000, committed=False),
            Access(3, "load", 0x60, pc=0x1000, killed=True),
            Access(4, "load", 0x80, pc=0x1000),
        ]
        cfg = Config(64, 2, 16, "lru", l2_capacity=512, l2_ways=4,
                     prefetcher="dcache-pc-stride-l2")
        result = run_model(trace, cfg)
        self.assertEqual(result["dcache_prefetch_train_accesses"], 1)
        self.assertEqual(result["dcache_prefetch_store_ignored"], 1)
        self.assertEqual(result["l2_prefetch_accesses"], 0)

    def test_data_prefetch_does_not_cross_page(self):
        trace = [Access(i * 100, "load", address, pc=0x1000)
                 for i, address in enumerate((0xfb0, 0xfd0, 0xff0))]
        cfg = Config(64, 2, 16, "lru", l2_capacity=512, l2_ways=4,
                     prefetcher="dcache-pc-stride-l2")
        result = run_model(trace, cfg)
        self.assertEqual(result["l2_prefetch_accesses"], 0)
        self.assertEqual(result["l2_prefetch_page_blocks"], 1)

    def test_small_stream_prefetcher_requires_stable_stream(self):
        trace = [Access(i * 100, "load", i * 16, pc=0x1000 + i * 4)
                 for i in range(5)]
        cfg = Config(64, 2, 16, "lru", l2_capacity=512, l2_ways=4,
                     prefetcher="dcache-stream-l2")
        result = run_model(trace, cfg)
        self.assertGreater(result["dcache_prefetch_confident"], 0)
        self.assertGreater(result["l2_prefetch_useful"], 0)


if __name__ == "__main__":
    unittest.main()
