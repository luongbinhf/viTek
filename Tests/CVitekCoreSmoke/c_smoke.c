#include "vitek_core.h"

#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void type_utf8_ascii(VitekSessionHandle *handle, const char *keys, char *out, size_t out_cap) {
    out[0] = '\0';
    size_t out_len = 0;
    char marked[256] = {0};
    VitekCommand cmds[8];

    for (size_t i = 0; keys[i] != '\0'; ++i) {
        bool pass = false;
        int32_t n = vitek_session_handle_key(handle, (uint32_t)(unsigned char)keys[i],
                                             VITEK_EVENT_CHARACTER, &pass, cmds, 8);
        for (int32_t j = 0; j < n && j < 8; ++j) {
            if (cmds[j].kind == VITEK_CMD_MARK && cmds[j].text_utf8 != NULL) {
                strncpy(marked, cmds[j].text_utf8, sizeof(marked) - 1);
                marked[sizeof(marked) - 1] = '\0';
            } else if (cmds[j].kind == VITEK_CMD_INSERT && cmds[j].text_utf8 != NULL) {
                marked[0] = '\0';
                size_t len = strlen(cmds[j].text_utf8);
                assert(out_len + len < out_cap);
                memcpy(out + out_len, cmds[j].text_utf8, len);
                out_len += len;
                out[out_len] = '\0';
            }
        }
        if (pass) {
            assert(out_len + 1 < out_cap);
            out[out_len++] = keys[i];
            out[out_len] = '\0';
        }
    }

    int32_t tail = vitek_session_flush(handle, cmds, 8);
    for (int32_t j = 0; j < tail && j < 8; ++j) {
        if (cmds[j].kind == VITEK_CMD_INSERT && cmds[j].text_utf8 != NULL) {
            size_t len = strlen(cmds[j].text_utf8);
            assert(out_len + len < out_cap);
            memcpy(out + out_len, cmds[j].text_utf8, len);
            out_len += len;
            out[out_len] = '\0';
        }
    }
}

int main(void) {
    assert(vitek_core_abi_version() == VITEK_CORE_ABI_VERSION);
    assert(vitek_core_version() != NULL && strlen(vitek_core_version()) > 0);

    VitekOptions opts = vitek_options_default();
    opts.automatically_detects_method = 1;
    VitekSessionHandle *handle = vitek_session_create(&opts);
    assert(handle != NULL);

    char out[256];
    type_utf8_ascii(handle, "Tooi yeeu tieengs Vieetj Nam ", out, sizeof(out));
    assert(strcmp(out, "Tôi yêu tiếng Việt Nam ") == 0);

    type_utf8_ascii(handle, "Tie6ng1 Vie65t ", out, sizeof(out));
    assert(strcmp(out, "Tiếng Việt ") == 0);

    const char *abbrs[] = {"md"};
    const char *exps[] = {"[{{cursor}}](url)"};
    assert(vitek_session_set_shortcuts(handle, abbrs, exps, 1) == 1);

    VitekCommand cmds[8];
    bool pass = false;
    (void)vitek_session_handle_key(handle, 'm', VITEK_EVENT_CHARACTER, &pass, cmds, 8);
    (void)vitek_session_handle_key(handle, 'd', VITEK_EVENT_CHARACTER, &pass, cmds, 8);
    int32_t n = vitek_session_handle_key(handle, ' ', VITEK_EVENT_CHARACTER, &pass, cmds, 8);
    assert(n == 2);
    assert(cmds[0].kind == VITEK_CMD_INSERT && strcmp(cmds[0].text_utf8, "[](url) ") == 0);
    assert(cmds[1].kind == VITEK_CMD_MOVE_CARET_LEFT && cmds[1].back_utf16 == 7 && cmds[1].back_chars == 7);

    char conv[128];
    assert(vitek_convert_text("Tôi yêu tiếng Việt", VITEK_CONVERT_STRIP_ACCENTS, conv, sizeof(conv)) > 0);
    assert(strcmp(conv, "Toi yeu tieng Viet") == 0);

    assert(vitek_convert_text("co so du lieu", VITEK_CONVERT_RESTORE_DIACRITICS_OFFLINE, conv, sizeof(conv)) > 0);
    assert(strcmp(conv, "cơ sở dữ liệu") == 0);

    assert(vitek_convert_text("chỉnh chu và chia sẽ", VITEK_CONVERT_PROOFREAD_SPELLING, conv, sizeof(conv)) > 0);
    assert(strcmp(conv, "chỉn chu và chia sẻ") == 0);

    assert(vitek_convert_text("mng ơi ko chỉnh chu", VITEK_CONVERT_POLISH_VIETNAMESE, conv, sizeof(conv)) > 0);
    assert(strcmp(conv, "Mọi người ơi không chỉn chu.") == 0);

    char calc[64];
    assert(vitek_inline_calculate("=45k*12", calc, sizeof(calc)) > 0);
    assert(strcmp(calc, "540.000") == 0);

    VitekCandidate cands[5];
    int32_t nc = vitek_session_suggest(handle, "=45k*12", "", 2, cands, 5);
    assert(nc == 2);
    assert(strcmp(cands[0].text_utf8, "540.000") == 0);
    assert(strcmp(cands[1].text_utf8, "Năm trăm bốn mươi nghìn") == 0);

    int32_t np = vitek_session_suggest_ex(handle, "cơ sở ", "", 5, true, cands, 5);
    bool found_du_lieu = false;
    for (int32_t i = 0; i < np && i < 5; ++i) {
        if (cands[i].text_utf8 != NULL && strcmp(cands[i].text_utf8, "dữ liệu") == 0) {
            found_du_lieu = true;
        }
    }
    assert(found_du_lieu);
    assert(vitek_session_suggest_ex(handle, "tiếng", "tiếng", 5, true, cands, 5) == 0);

    const char *dirty_backup = "{\"formatVersion\":1,\"exportedAt\":100,\"settings\":{\"toneStyle\":\"traditional\"},\"pinnedClipboard\":[{\"text\":\"ghp_1234567890abcdefghijklmnopqrstuvwx\",\"alias\":\"tok\",\"ts\":1},{\"text\":\"482910\",\"alias\":\"otp\",\"ts\":2},{\"text\":\"Chào bạn\",\"alias\":\"A\",\"ts\":3}]}";
    char backup_buf[1024];
    assert(vitek_backup_validate_and_normalize(dirty_backup, backup_buf, sizeof(backup_buf)) > 0);
    assert(strstr(backup_buf, "ghp_") == NULL);
    assert(strstr(backup_buf, "482910") == NULL);
    assert(strstr(backup_buf, "Chào bạn") != NULL);
    assert(vitek_backup_validate_and_normalize("{\"formatVersion\":99}", NULL, 0) == -1);

    const char *incoming_backup = "{\"formatVersion\":1,\"exportedAt\":200,\"settings\":{\"toneStyle\":\"modern\"},\"shortcuts\":{\"ko\":\"không\"}}";
    char merged_buf[1024];
    assert(vitek_backup_merge(backup_buf, incoming_backup, merged_buf, sizeof(merged_buf)) > 0);
    assert(strstr(merged_buf, "\"toneStyle\": \"modern\"") != NULL);
    assert(strstr(merged_buf, "\"ko\": \"không\"") != NULL);

    /* Cross-platform `.viteksync` v1 E2EE (C11 ABI v1 additive symbols #29 & #30) */
    char env1[2048];
    char env2[2048];
    char dec_buf[2048];
    int32_t e1_len = vitek_backup_encrypt(merged_buf, "test-passphrase-2026", 10000u, env1, sizeof(env1));
    int32_t e2_len = vitek_backup_encrypt(merged_buf, "test-passphrase-2026", 10000u, env2, sizeof(env2));
    assert(e1_len > 0 && e2_len > 0);
    assert(strcmp(env1, env2) != 0); /* fresh CSPRNG salt/nonce */
    assert(vitek_backup_decrypt(env1, "test-passphrase-2026", dec_buf, sizeof(dec_buf)) > 0);
    assert(strcmp(dec_buf, merged_buf) == 0);
    assert(vitek_backup_decrypt(env1, "wrong-passphrase", dec_buf, sizeof(dec_buf)) == -1);
    char *ct_pos = strstr(env1, "\"ciphertext\": \"");
    assert(ct_pos != NULL);
    ct_pos += 15 + 4;
    *ct_pos = (*ct_pos == 'A') ? 'B' : 'A';
    assert(vitek_backup_decrypt(env1, "test-passphrase-2026", dec_buf, sizeof(dec_buf)) == -1);

    /* Domain vocabulary packs (C11 ABI v1 additive symbol #28) */
    assert(vitek_session_set_vocabulary_packs(handle, "") == 0u);
    assert(vitek_session_suggest_ex(handle, "triển khai lên ", "", 5, true, cands, 5) == 0);
    type_utf8_ascii(handle, "terraform ", out, sizeof(out));
    assert(strcmp(out, "teraform ") == 0);

    assert(vitek_session_set_vocabulary_packs(handle, "tech,finance") == 3u);
    type_utf8_ascii(handle, "terraform offshore ", out, sizeof(out));
    assert(strcmp(out, "terraform offshore ") == 0);
    int32_t dp_n = vitek_session_suggest_ex(handle, "triển khai lên ", "", 5, true, cands, 5);
    bool found_prod = false;
    for (int32_t i = 0; i < dp_n && i < 5; ++i) {
        if (cands[i].text_utf8 != NULL && strcmp(cands[i].text_utf8, "production") == 0) {
            found_prod = true;
        }
    }
    assert(found_prod);
    assert(vitek_session_set_vocabulary_packs(handle, "") == 0u);

    vitek_session_destroy(handle);
    printf("PASS C11 ABI smoke test (ABI v%u, core %s)\n", vitek_core_abi_version(), vitek_core_version());
    return 0;
}
