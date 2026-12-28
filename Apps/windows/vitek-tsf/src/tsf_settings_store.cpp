#include "tsf_settings_store.hpp"

#include <fstream>
#include <sstream>

namespace vitek::tsf_host {

TsfSettingsStore::TsfSettingsStore(std::string file_path)
    : file_path_(std::move(file_path)) {}

void TsfSettingsStore::set_path(std::string file_path) {
    if (file_path_ != file_path) {
        file_path_ = std::move(file_path);
        has_loaded_ = false;
        last_mtime_ = {};
    }
}

bool TsfSettingsStore::load_if_changed(VitekTsfAdapter &adapter) {
    namespace fs = std::filesystem;
    if (file_path_.empty()) {
        return false;
    }
    std::error_code ec;
    const fs::path p(file_path_);
    if (!fs::exists(p, ec) || ec) {
        return false;
    }
    const auto mtime = fs::last_write_time(p, ec);
    if (ec) {
        return false;
    }
    if (has_loaded_ && mtime == last_mtime_) {
        return false;
    }
    if (!load(adapter)) {
        return false;
    }
    last_mtime_ = mtime;
    has_loaded_ = true;
    return true;
}

bool TsfSettingsStore::load(VitekTsfAdapter &adapter) {
    namespace fs = std::filesystem;
    if (file_path_.empty()) {
        return false;
    }
    std::ifstream ifs(file_path_, std::ios::binary);
    if (!ifs.is_open()) {
        return false;
    }
    std::ostringstream oss;
    oss << ifs.rdbuf();
    if (!adapter.import_and_merge_backup_json(oss.str())) {
        return false;
    }
    std::error_code ec;
    const auto mtime = fs::last_write_time(fs::path(file_path_), ec);
    if (!ec) {
        last_mtime_ = mtime;
        has_loaded_ = true;
    }
    return true;
}

bool TsfSettingsStore::save_from_adapter(const VitekTsfAdapter &adapter, std::int64_t exported_at_epoch) {
    namespace fs = std::filesystem;
    if (file_path_.empty()) {
        return false;
    }
    const std::string json = adapter.export_backup_json(exported_at_epoch);
    if (json.empty()) {
        return false;
    }
    const fs::path target(file_path_);
    std::error_code ec;
    if (target.has_parent_path()) {
        fs::create_directories(target.parent_path(), ec);
        if (ec) {
            return false;
        }
    }
    const fs::path tmp = target.string() + ".tmp";
    {
        std::ofstream ofs(tmp, std::ios::binary | std::ios::trunc);
        if (!ofs.is_open()) {
            return false;
        }
        ofs.write(json.data(), static_cast<std::streamsize>(json.size()));
        ofs.flush();
        if (!ofs.good()) {
            return false;
        }
    }
    fs::rename(tmp, target, ec);
    if (ec) {
        fs::remove(tmp, ec);
        return false;
    }
    const auto mtime = fs::last_write_time(target, ec);
    if (!ec) {
        last_mtime_ = mtime;
        has_loaded_ = true;
    }
    return true;
}

bool TsfSettingsStore::sync_encrypted_folder_and_save(
    VitekTsfAdapter &adapter,
    const std::string &sync_dir,
    const std::string &passphrase,
    std::int64_t exported_at_epoch,
    std::uint32_t iterations
) {
    if (!adapter.sync_encrypted_folder(sync_dir, passphrase, exported_at_epoch, iterations)) {
        return false;
    }
    if (!file_path_.empty()) {
        return save_from_adapter(adapter, exported_at_epoch);
    }
    return true;
}

} // namespace vitek::tsf_host
