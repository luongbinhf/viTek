package io.github.luongbinhf.vitek.ui

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import io.github.luongbinhf.vitek.core.VitekCoreBridge

/**
 * Minimal 2-tab Material 3 Expressive companion app matching iOS ViTekApp (Bàn phím & Cài đặt).
 */
class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            MaterialTheme {
                Surface(modifier = Modifier.fillMaxSize()) {
                    ViTekHomeScreen()
                }
            }
        }
    }
}

@Composable
private fun ViTekHomeScreen() {
    var tab by remember { mutableIntStateOf(0) }
    Scaffold(
        bottomBar = {
            NavigationBar {
                NavigationBarItem(
                    selected = tab == 0,
                    onClick = { tab = 0 },
                    icon = { Text("⌨") },
                    label = { Text("Bàn phím") }
                )
                NavigationBarItem(
                    selected = tab == 1,
                    onClick = { tab = 1 },
                    icon = { Text("⚙") },
                    label = { Text("Cài đặt") }
                )
            }
        }
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .verticalScroll(rememberScrollState())
                .padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            if (tab == 0) {
                KeyboardTab()
            } else {
                SettingsTab()
            }
        }
    }
}

@Composable
private fun KeyboardTab() {
    val context = LocalContext.current
    var sampleText by remember { mutableStateOf("") }
    Text("viTek Keyboard", style = MaterialTheme.typography.headlineMedium)
    Text(
        "100% offline • Không xin quyền INTERNET • Hỗ trợ 16 KB memory page",
        style = MaterialTheme.typography.bodyMedium
    )
    Button(
        onClick = { context.startActivity(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)) },
        modifier = Modifier.fillMaxWidth()
    ) {
        Text("Bật viTek trong Cài đặt bàn phím")
    }
    OutlinedTextField(
        value = sampleText,
        onValueChange = { sampleText = it },
        label = { Text("Gõ thử Telex / VNI tại đây") },
        modifier = Modifier.fillMaxWidth()
    )
}

@Composable
private fun SettingsTab() {
    val context = LocalContext.current
    val prefs = remember { context.getSharedPreferences("vitek_backup_v1", Context.MODE_PRIVATE) }
    var backupStatus by remember { mutableStateOf<String?>(null) }
    var e2eePassphrase by remember { mutableStateOf("") }
    val packDefs = remember {
        listOf(
            "tech" to "Công nghệ & DevOps",
            "finance" to "Tài chính & Kế toán",
            "legal" to "Pháp lý & Hành chính",
            "medical" to "Y tế & Sức khoẻ"
        )
    }
    var enabledPacks by remember {
        mutableStateOf(
            (prefs.getString("vocabulary_packs", "") ?: "")
                .split(',')
                .map { it.trim().lowercase() }
                .filter { it.isNotEmpty() }
                .toSet()
        )
    }

    fun formatPacksCsv(packs: Set<String>): String =
        packDefs.map { it.first }.filter { packs.contains(it) }.joinToString(",")

    fun updateStoredPacksInJson(baseJson: String, csv: String): String {
        val obj = org.json.JSONObject(baseJson)
        val settings = obj.optJSONObject("settings") ?: org.json.JSONObject()
        settings.put("vocabularyPacks", csv)
        obj.put("settings", settings)
        return obj.toString()
    }

    val defaultLocalBackup = """{"formatVersion":1,"exportedAt":0,"settings":{},"shortcuts":{},"customEnglishWords":[],"pinnedClipboard":[]}"""
    val exportLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.CreateDocument("application/json")
    ) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        runCatching {
            val stored = prefs.getString("bundle_json", defaultLocalBackup) ?: defaultLocalBackup
            val withPacks = runCatching { updateStoredPacksInJson(stored, formatPacksCsv(enabledPacks)) }.getOrDefault(stored)
            val normalized = runCatching { VitekCoreBridge.validateBackup(withPacks) }.getOrNull() ?: withPacks
            context.contentResolver.openOutputStream(uri)?.use { stream ->
                stream.write(normalized.toByteArray(Charsets.UTF_8))
            }
            backupStatus = "Đã xuất tệp .vitekbackup (đã tự động lọc mật khẩu & OTP)."
        }.onFailure {
            backupStatus = "Không thể xuất tệp: ${it.localizedMessage}"
        }
    }

    val importLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocument()
    ) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        runCatching {
            val incoming = context.contentResolver.openInputStream(uri)?.use { stream ->
                stream.readBytes().toString(Charsets.UTF_8)
            } ?: error("Không thể đọc tệp.")
            val local = prefs.getString("bundle_json", defaultLocalBackup) ?: defaultLocalBackup
            val merged = VitekCoreBridge.mergeBackup(local, incoming)
            if (merged == null) {
                backupStatus = "Tệp sao lưu không hợp lệ hoặc phiên bản không được hỗ trợ."
            } else {
                val importedPacks = runCatching {
                    val obj = org.json.JSONObject(merged)
                    val csv = obj.optJSONObject("settings")?.optString("vocabularyPacks", "") ?: ""
                    csv.split(',').map { it.trim().lowercase() }.filter { it.isNotEmpty() }.toSet()
                }.getOrDefault(enabledPacks)
                enabledPacks = importedPacks
                prefs.edit()
                    .putString("bundle_json", merged)
                    .putString("vocabulary_packs", formatPacksCsv(importedPacks))
                    .apply()
                backupStatus = "Đã nhập & gộp tệp .vitekbackup thành công (chống hồi sinh mục đã xoá)."
            }
        }.onFailure {
            backupStatus = "Không thể nhập tệp: ${it.localizedMessage}"
        }
    }

    val exportEncryptedLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.CreateDocument("application/json")
    ) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        val pass = e2eePassphrase.trim()
        if (pass.isEmpty()) {
            backupStatus = "Vui lòng nhập mật khẩu mã hoá E2EE."
            return@rememberLauncherForActivityResult
        }
        runCatching {
            val stored = prefs.getString("bundle_json", defaultLocalBackup) ?: defaultLocalBackup
            val withPacks = runCatching { updateStoredPacksInJson(stored, formatPacksCsv(enabledPacks)) }.getOrDefault(stored)
            val encrypted = VitekCoreBridge.encryptBackup(withPacks, pass, 0)
                ?: error("Mã hoá E2EE thất bại.")
            context.contentResolver.openOutputStream(uri)?.use { stream ->
                stream.write(encrypted.toByteArray(Charsets.UTF_8))
            }
            backupStatus = "Đã xuất tệp mã hoá .viteksync (ChaCha20-Poly1305, 0 quyền INTERNET)."
        }.onFailure {
            backupStatus = "Không thể xuất tệp mã hoá: ${it.localizedMessage}"
        }
    }

    val importEncryptedLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenDocument()
    ) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        val pass = e2eePassphrase.trim()
        if (pass.isEmpty()) {
            backupStatus = "Vui lòng nhập mật khẩu mã hoá E2EE."
            return@rememberLauncherForActivityResult
        }
        runCatching {
            val env = context.contentResolver.openInputStream(uri)?.use { stream ->
                stream.readBytes().toString(Charsets.UTF_8)
            } ?: error("Không thể đọc tệp.")
            val incoming = VitekCoreBridge.decryptBackup(env, pass)
            if (incoming == null) {
                backupStatus = "Giải mã thất bại (sai mật khẩu hoặc tệp bị chỉnh sửa)."
            } else {
                val local = prefs.getString("bundle_json", defaultLocalBackup) ?: defaultLocalBackup
                val merged = VitekCoreBridge.mergeBackup(local, incoming)
                if (merged == null) {
                    backupStatus = "Không thể gộp dữ liệu sau giải mã."
                } else {
                    val importedPacks = runCatching {
                        val obj = org.json.JSONObject(merged)
                        val csv = obj.optJSONObject("settings")?.optString("vocabularyPacks", "") ?: ""
                        csv.split(',').map { it.trim().lowercase() }.filter { it.isNotEmpty() }.toSet()
                    }.getOrDefault(enabledPacks)
                    enabledPacks = importedPacks
                    prefs.edit()
                        .putString("bundle_json", merged)
                        .putString("vocabulary_packs", formatPacksCsv(importedPacks))
                        .apply()
                    backupStatus = "Đã giải mã & gộp tệp .viteksync thành công."
                }
            }
        }.onFailure {
            backupStatus = "Không thể nhập tệp mã hoá: ${it.localizedMessage}"
        }
    }

    Text("Quyền riêng tư & Kiến trúc", style = MaterialTheme.typography.titleLarge)
    Text("• Lõi Rust thuần std (CoreRust/vitek-core) qua C11 ABI v1.")
    Text("• Không có GMS, Firebase hay analytics.")
    Text("• Gõ trực tiếp không gạch chân (không dùng setComposingText).")
    Text("• Thanh gợi ý mặc định tắt để gõ tập trung, không gây rối mắt.")
    Text("• Tự tắt học từ trên ô mật khẩu và chế độ ẩn danh trình duyệt.")

    Text("Gói từ vựng chuyên ngành (tuỳ chọn)", style = MaterialTheme.typography.titleMedium)
    packDefs.forEach { (id, title) ->
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Text(title, style = MaterialTheme.typography.bodyMedium)
            Switch(
                checked = enabledPacks.contains(id),
                onCheckedChange = { checked ->
                    val next = if (checked) enabledPacks + id else enabledPacks - id
                    enabledPacks = next
                    prefs.edit().putString("vocabulary_packs", formatPacksCsv(next)).apply()
                }
            )
        }
    }

    Text("Sao lưu đa nền tảng (.vitekbackup)", style = MaterialTheme.typography.titleMedium)
    Button(
        onClick = { exportLauncher.launch("viTek-backup.vitekbackup") },
        modifier = Modifier.fillMaxWidth()
    ) {
        Text("Xuất tệp .vitekbackup…")
    }
    OutlinedButton(
        onClick = { importLauncher.launch(arrayOf("application/json", "text/plain", "*/*")) },
        modifier = Modifier.fillMaxWidth()
    ) {
        Text("Nhập & Gộp .vitekbackup…")
    }

    Text("Đồng bộ mã hoá E2EE (.viteksync)", style = MaterialTheme.typography.titleMedium)
    Text(
        "Dùng qua Syncthing / Nextcloud / thư mục local bằng Android SAF — vẫn giữ 0 quyền INTERNET.",
        style = MaterialTheme.typography.bodySmall
    )
    OutlinedTextField(
        value = e2eePassphrase,
        onValueChange = { e2eePassphrase = it },
        label = { Text("Mật khẩu mã hoá E2EE") },
        visualTransformation = PasswordVisualTransformation(),
        modifier = Modifier.fillMaxWidth()
    )
    Button(
        onClick = { exportEncryptedLauncher.launch("viTek-sync.viteksync") },
        enabled = e2eePassphrase.trim().isNotEmpty(),
        modifier = Modifier.fillMaxWidth()
    ) {
        Text("Xuất tệp mã hoá .viteksync…")
    }
    OutlinedButton(
        onClick = { importEncryptedLauncher.launch(arrayOf("application/json", "text/plain", "*/*")) },
        enabled = e2eePassphrase.trim().isNotEmpty(),
        modifier = Modifier.fillMaxWidth()
    ) {
        Text("Nhập & Gộp .viteksync…")
    }
    backupStatus?.let { status ->
        Text(status, style = MaterialTheme.typography.bodySmall)
    }
}
