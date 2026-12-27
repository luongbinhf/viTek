package io.github.luongbinhf.vitek.ui

import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp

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
    Text("Quyền riêng tư & Kiến trúc", style = MaterialTheme.typography.titleLarge)
    Text("• Lõi Rust thuần std (CoreRust/vitek-core) qua C11 ABI v1.")
    Text("• Không có GMS, Firebase hay analytics.")
    Text("• Gõ trực tiếp không gạch chân (không dùng setComposingText).")
    Text("• Thanh gợi ý mặc định tắt để gõ tập trung, không gây rối mắt.")
    Text("• Tự tắt học từ trên ô mật khẩu và chế độ ẩn danh trình duyệt.")
}
