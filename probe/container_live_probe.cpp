// =============================================================================
//  probe/container_live_probe.cpp
//
//  独立探针：只验证 container_pool 的 live bitset 与 for_each_live 顺序，
//  不启动窗口、不加载脚本。它不属于引擎源码，也不链接脚本/绘制层。
//
//  断言：
//    · 分配后按槽位升序回调
//    · kill 后 dead 槽立即从 live 集合消失
//    · 帧末 recycle 后 dead 槽不重新变成 live
//    · 回收后复用槽仍按槽位升序出现
// =============================================================================

#include "container/pool.hpp"

#include <cstdio>
#include <initializer_list>
#include <vector>

using namespace wag::container;

namespace {

bool expect_sequence(const std::vector<int>& actual,
                     std::initializer_list<int> expected, const char* what) {
    if (actual.size() != expected.size()) {
        std::printf("container_live_probe: %s: got %zu items, want %zu\n", what,
                    actual.size(), expected.size());
        return false;
    }
    std::size_t i = 0;
    for (const int value : expected) {
        if (actual[i] != value) {
            std::printf("container_live_probe: %s: at %zu got %d, want %d\n",
                        what, i, actual[i], value);
            return false;
        }
        ++i;
    }
    return true;
}

std::vector<int> collect_live(const container_pool& pool) {
    std::vector<int> values;
    pool.for_each_live([&values](const container& c) {
        values.push_back(static_cast<int>(c.x));
    });
    return values;
}

} // namespace

int main() {
    container_pool pool(0, "live-bitset-probe");
    handle handles[6] = {};

    for (int i = 0; i < 6; ++i) {
        container* c = pool.try_allocate(handles[i]);
        if (c == nullptr) {
            std::printf("container_live_probe: allocation %d failed\n", i);
            return 1;
        }
        const std::uint32_t index = handle_index(handles[i]);
        if (index != static_cast<std::uint32_t>(i)) {
            std::printf("container_live_probe: allocation %d got index %u\n", i,
                        index);
            return 1;
        }
        c->x = static_cast<float>(index);
    }

    if (!expect_sequence(collect_live(pool), {0, 1, 2, 3, 4, 5},
                         "fresh allocation")) {
        return 1;
    }

    pool.kill(handles[1]);
    pool.kill(handles[4]);
    if (!expect_sequence(collect_live(pool), {0, 2, 3, 5},
                         "after kill")) {
        return 1;
    }

    pool.recycle_dead();
    if (!expect_sequence(collect_live(pool), {0, 2, 3, 5},
                         "after recycle before reuse")) {
        return 1;
    }

    handle reused[2] = {};
    for (int i = 0; i < 2; ++i) {
        container* c = pool.try_allocate(reused[i]);
        if (c == nullptr) {
            std::printf("container_live_probe: reuse %d failed\n", i);
            return 1;
        }
        c->x = static_cast<float>(handle_index(reused[i]));
    }

    // 回收后的空闲顺序是 dead 顺序的反面：先复用 4，再复用 1；
    // 无论创建先后如何，遍历必须仍按槽位 0..5 升序。
    if (!expect_sequence(collect_live(pool), {0, 1, 2, 3, 4, 5},
                         "after recycle and reuse")) {
        return 1;
    }

    pool.kill(handles[0]);
    pool.kill(handles[2]);
    pool.kill(handles[3]);
    pool.kill(handles[5]);
    pool.kill(reused[0]);
    pool.kill(reused[1]);
    if (!collect_live(pool).empty()) {
        std::printf("container_live_probe: dead containers remained live\n");
        return 1;
    }

    std::printf("CONTAINER_LIVE_PROBE PASS\n");
    return 0;
}
