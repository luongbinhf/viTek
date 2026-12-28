#ifndef VITEK_TSF_SETTINGS_STORE_HPP
#define VITEK_TSF_SETTINGS_STORE_HPP

#include "vitek_tsf_adapter.hpp"

#include <cstdint>
#include <filesystem>
#include <string>

namespace vitek::tsf_host {

/// Cross-platform settings persistence & zero-restart mtime hot-reload helper
/// backed by canonical `.vitekbackup` v1 JSON. Used by both `vitek_tsf.dll` and `viTekSettings.exe`.
class TsfSettingsStore {
public:
    explicit TsfSettingsStore(std::string file_path = {});

    void set_path(std::string file_path);
    const std::string &path() const { return file_path_; }

    /// Loads settings into `adapter` only if the file exists and its modification time changed.
    /// Returns true if settings were loaded/reloaded.
    bool load_if_changed(VitekTsfAdapter &adapter);

    /// Force-loads settings from disk into `adapter`.
    bool load(VitekTsfAdapter &adapter);

    /// Atomically saves canonical `.vitekbackup` v1 JSON exported from `adapter`.
    bool save_from_adapter(const VitekTsfAdapter &adapter, std::int64_t exported_at_epoch = 0);

    /// Performs atomic E2EE `.viteksync` v1 folder sync and persists merged result locally.
    bool sync_encrypted_folder_and_save(
        VitekTsfAdapter &adapter,
        const std::string &sync_dir,
        const std::string &passphrase,
        std::int64_t exported_at_epoch = 0,
        std::uint32_t iterations = 0
    );

private:
    std::string file_path_;
    bool has_loaded_ = false;
    std::filesystem::file_time_type last_mtime_{};
};

} // namespace vitek::tsf_host

#endif // VITEK_TSF_SETTINGS_STORE_HPP
