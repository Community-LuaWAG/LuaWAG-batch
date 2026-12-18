#include "platform/steam_bridge.hpp"

#include <charconv>
#include <filesystem>
#include <fstream>
#include <memory>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#if defined(WAG_HAVE_STEAM)
#include <steam/steam_api.h>
#endif

namespace wag::platform::steam {
namespace {

bool g_initialized = false;
bool g_overlay_active = false;
#if defined(WAG_HAVE_STEAM)
std::uint64_t g_app_id = 0;
#endif
std::vector<event> g_events;

#if defined(WAG_HAVE_STEAM)
class overlay_callback {
public:
    STEAM_CALLBACK(overlay_callback, OnGameOverlayActivated,
                   GameOverlayActivated_t);
};

void overlay_callback::OnGameOverlayActivated(
    GameOverlayActivated_t* callback) {
    const bool active = callback != nullptr && callback->m_bActive != 0;
    g_overlay_active = active;

    event ev;
    ev.kind = event_kind::overlay_changed;
    ev.active = active;
    g_events.push_back(std::move(ev));
}

std::unique_ptr<overlay_callback> g_overlay_callback;

class stats_callback {
public:
    STEAM_CALLBACK(stats_callback, OnUserStatsReceived, UserStatsReceived_t);
    STEAM_CALLBACK(stats_callback, OnUserStatsStored, UserStatsStored_t);
    STEAM_CALLBACK(stats_callback, OnAchievementStored, UserAchievementStored_t);
};

void stats_callback::OnUserStatsReceived(UserStatsReceived_t* callback) {
    if (callback == nullptr || callback->m_nGameID != g_app_id) {
        return;
    }
    event ev;
    ev.kind = event_kind::user_stats_received;
    ev.result = static_cast<int>(callback->m_eResult);
    g_events.push_back(std::move(ev));
}

void stats_callback::OnUserStatsStored(UserStatsStored_t* callback) {
    if (callback == nullptr || callback->m_nGameID != g_app_id) {
        return;
    }
    event ev;
    ev.kind = event_kind::user_stats_stored;
    ev.result = static_cast<int>(callback->m_eResult);
    g_events.push_back(std::move(ev));
}

void stats_callback::OnAchievementStored(UserAchievementStored_t* callback) {
    if (callback == nullptr || callback->m_nGameID != g_app_id) {
        return;
    }
    event ev;
    ev.kind = event_kind::achievement_stored;
    ev.name = callback->m_rgchAchievementName;
    ev.current = static_cast<int>(callback->m_nCurProgress);
    ev.max = static_cast<int>(callback->m_nMaxProgress);
    g_events.push_back(std::move(ev));
}

std::unique_ptr<stats_callback> g_stats_callback;

bool read_app_id(std::uint32_t& app_id, std::string& error) {
    std::ifstream file("steam_appid.txt");
    if (!file) {
        return false;
    }

    std::string text;
    std::getline(file, text);
    while (!text.empty() &&
           (text.back() == '\r' || text.back() == ' ' || text.back() == '\t')) {
        text.pop_back();
    }
    if (text.empty()) {
        error = "steam_appid.txt 为空";
        return false;
    }

    std::uint32_t parsed = 0;
    const char* begin = text.data();
    const char* end = begin + text.size();
    const auto result = std::from_chars(begin, end, parsed);
    if (result.ec != std::errc{} || result.ptr != end || parsed == 0) {
        error = "steam_appid.txt 无法解析为有效 AppID";
        return false;
    }

    app_id = parsed;
    return true;
}

std::string init_error_text(ESteamAPIInitResult result, const SteamErrMsg& err) {
    if (err[0] != '\0') {
        return std::string(err);
    }

    switch (result) {
    case k_ESteamAPIInitResult_NoSteamClient:
        return "Steam 客户端未运行或无法连接";
    case k_ESteamAPIInitResult_VersionMismatch:
        return "Steamworks 接口 / 版本不匹配";
    case k_ESteamAPIInitResult_FailedGeneric:
        return "SteamAPI_Init 失败（未知错误）";
    case k_ESteamAPIInitResult_OK:
        return {};
    default:
        return "未知错误";
    }
}
#endif

} // namespace

init_result initialize() {
#if defined(WAG_HAVE_STEAM)
    if (g_initialized) {
        return {true, false, {}};
    }

    std::uint32_t app_id = 0;
    std::string app_id_error;
    if (read_app_id(app_id, app_id_error)) {
        if (SteamAPI_RestartAppIfNecessary(app_id)) {
            return {false, true, {}};
        }
    } else if (!app_id_error.empty()) {
        return {false, false, app_id_error};
    }

    SteamErrMsg err{};
    const ESteamAPIInitResult result = SteamAPI_InitEx(&err);
    if (result == k_ESteamAPIInitResult_OK) {
        g_initialized = true;
        g_overlay_active = false;
        g_app_id = SteamUtils()->GetAppID();
        g_events.clear();
        g_overlay_callback = std::make_unique<overlay_callback>();
        g_stats_callback = std::make_unique<stats_callback>();
        return {true, false, {}};
    }

    return {false, false, init_error_text(result, err)};
#else
    return {false, false, "非 Steam 构建"};
#endif
}

void shutdown() {
#if defined(WAG_HAVE_STEAM)
    if (g_initialized) {
        g_stats_callback.reset();
        g_overlay_callback.reset();
        g_overlay_active = false;
        g_events.clear();
        SteamAPI_Shutdown();
        g_initialized = false;
    }
#endif
}

void pump() {
#if defined(WAG_HAVE_STEAM)
    if (g_initialized) {
        SteamAPI_RunCallbacks();
    }
#endif
}

bool initialized() noexcept { return g_initialized; }

bool overlay_active() noexcept { return g_overlay_active; }

std::string user_id() {
#if defined(WAG_HAVE_STEAM)
    if (g_initialized) {
        const CSteamID id = SteamUser()->GetSteamID();
        return std::to_string(id.ConvertToUint64());
    }
#endif
    return {};
}

std::string user_name() {
#if defined(WAG_HAVE_STEAM)
    if (g_initialized) {
        const char* name = SteamFriends()->GetPersonaName();
        return name != nullptr ? std::string(name) : std::string();
    }
#endif
    return {};
}

bool achievement_unlock(const std::string& name) {
#if defined(WAG_HAVE_STEAM)
    return g_initialized && !name.empty() &&
           SteamUserStats()->SetAchievement(name.c_str());
#else
    (void)name;
    return false;
#endif
}

bool achievement_is_unlocked(const std::string& name, bool& unlocked) {
#if defined(WAG_HAVE_STEAM)
    unlocked = false;
    if (!g_initialized || name.empty()) {
        return false;
    }
    bool achieved = false;
    if (!SteamUserStats()->GetAchievement(name.c_str(), &achieved)) {
        return false;
    }
    unlocked = achieved;
    return true;
#else
    (void)name;
    unlocked = false;
    return false;
#endif
}

bool set_stat_int(const std::string& name, std::int32_t value) {
#if defined(WAG_HAVE_STEAM)
    return g_initialized && !name.empty() &&
           SteamUserStats()->SetStat(name.c_str(), value);
#else
    (void)name;
    (void)value;
    return false;
#endif
}

bool get_stat_int(const std::string& name, std::int32_t& value) {
#if defined(WAG_HAVE_STEAM)
    value = 0;
    if (!g_initialized || name.empty()) {
        return false;
    }
    std::int32_t got = 0;
    if (!SteamUserStats()->GetStat(name.c_str(), &got)) {
        return false;
    }
    value = got;
    return true;
#else
    (void)name;
    value = 0;
    return false;
#endif
}

bool set_stat_float(const std::string& name, float value) {
#if defined(WAG_HAVE_STEAM)
    return g_initialized && !name.empty() &&
           SteamUserStats()->SetStat(name.c_str(), value);
#else
    (void)name;
    (void)value;
    return false;
#endif
}

bool get_stat_float(const std::string& name, float& value) {
#if defined(WAG_HAVE_STEAM)
    value = 0.0f;
    if (!g_initialized || name.empty()) {
        return false;
    }
    float got = 0.0f;
    if (!SteamUserStats()->GetStat(name.c_str(), &got)) {
        return false;
    }
    value = got;
    return true;
#else
    (void)name;
    value = 0.0f;
    return false;
#endif
}

bool update_avg_rate(const std::string& name, float count,
                     double session_length) {
#if defined(WAG_HAVE_STEAM)
    return g_initialized && !name.empty() &&
           SteamUserStats()->UpdateAvgRateStat(name.c_str(), count,
                                               session_length);
#else
    (void)name;
    (void)count;
    (void)session_length;
    return false;
#endif
}

bool store_stats() {
#if defined(WAG_HAVE_STEAM)
    return g_initialized && SteamUserStats()->StoreStats();
#else
    return false;
#endif
}

std::vector<event> drain_events() {
    std::vector<event> out;
    out.swap(g_events);
    return out;
}

} // namespace wag::platform::steam
