#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace wag::platform::steam {

struct init_result {
    bool ok = false;
    bool restart_requested = false;
    std::string error;
};

enum class event_kind {
    overlay_changed,
    user_stats_received,
    user_stats_stored,
    achievement_stored,
};

struct event {
    event_kind kind = event_kind::overlay_changed;
    bool active = false;
    int result = 0;
    std::string name;
    int current = 0;
    int max = 0;
};

/// Steam 构建中初始化 Steamworks。
/// 非 Steam 构建返回 {false, "非 Steam 构建"}，但调用方不应调用它。
init_result initialize();

void shutdown();

/// 主循环内的回调泵；非 Steam 构建为空实现。
void pump();

[[nodiscard]] bool initialized() noexcept;

[[nodiscard]] bool overlay_active() noexcept;

[[nodiscard]] std::string user_id();
[[nodiscard]] std::string user_name();

[[nodiscard]] bool achievement_unlock(const std::string& name);
[[nodiscard]] bool achievement_is_unlocked(const std::string& name,
                                           bool& unlocked);
[[nodiscard]] bool set_stat_int(const std::string& name, std::int32_t value);
[[nodiscard]] bool get_stat_int(const std::string& name, std::int32_t& value);
[[nodiscard]] bool set_stat_float(const std::string& name, float value);
[[nodiscard]] bool get_stat_float(const std::string& name, float& value);
[[nodiscard]] bool update_avg_rate(const std::string& name, float count,
                                   double session_length);
[[nodiscard]] bool store_stats();

/// 取走回调队列。只在主线程调用；返回后队列为空。
[[nodiscard]] std::vector<event> drain_events();

} // namespace wag::platform::steam
