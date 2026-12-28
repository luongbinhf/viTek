#include "vitek_core.h"

#include <jni.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static jclass find_string_class(JNIEnv *env) {
    return (*env)->FindClass(env, "java/lang/String");
}

static jstring make_jstring_utf8(JNIEnv *env, const char *utf8) {
    if (utf8 == NULL) {
        return (*env)->NewStringUTF(env, "");
    }
    /* JNI NewStringUTF expects Modified UTF-8; for full Unicode (including 4-byte emoji),
       construct java.lang.String via new String(byte[], "UTF-8") so surrogate pairs are exact. */
    size_t len = strlen(utf8);
    if (len == 0) {
        return (*env)->NewStringUTF(env, "");
    }
    int is_ascii = 1;
    for (size_t i = 0; i < len; ++i) {
        if ((unsigned char)utf8[i] >= 0x80u) {
            is_ascii = 0;
            break;
        }
    }
    if (is_ascii) {
        return (*env)->NewStringUTF(env, utf8);
    }
    jbyteArray bytes = (*env)->NewByteArray(env, (jsize)len);
    if (bytes == NULL) {
        return NULL;
    }
    (*env)->SetByteArrayRegion(env, bytes, 0, (jsize)len, (const jbyte *)utf8);
    jclass str_cls = find_string_class(env);
    jmethodID ctor = (*env)->GetMethodID(env, str_cls, "<init>", "([BLjava/lang/String;)V");
    jstring charset = (*env)->NewStringUTF(env, "UTF-8");
    jstring res = (jstring)(*env)->NewObject(env, str_cls, ctor, bytes, charset);
    (*env)->DeleteLocalRef(env, charset);
    (*env)->DeleteLocalRef(env, bytes);
    (*env)->DeleteLocalRef(env, str_cls);
    return res;
}

static char *dup_jstring_utf8(JNIEnv *env, jstring jstr) {
    if (jstr == NULL) {
        return NULL;
    }
    jclass str_cls = find_string_class(env);
    jmethodID get_bytes = (*env)->GetMethodID(env, str_cls, "getBytes", "(Ljava/lang/String;)[B");
    jstring charset = (*env)->NewStringUTF(env, "UTF-8");
    jbyteArray bytes = (jbyteArray)(*env)->CallObjectMethod(env, jstr, get_bytes, charset);
    (*env)->DeleteLocalRef(env, charset);
    (*env)->DeleteLocalRef(env, str_cls);
    if (bytes == NULL || (*env)->ExceptionCheck(env)) {
        return NULL;
    }
    jsize len = (*env)->GetArrayLength(env, bytes);
    char *out = (char *)malloc((size_t)len + 1u);
    if (out != NULL) {
        if (len > 0) {
            (*env)->GetByteArrayRegion(env, bytes, 0, len, (jbyte *)out);
        }
        out[len] = '\0';
    }
    (*env)->DeleteLocalRef(env, bytes);
    return out;
}

static jobjectArray pack_commands(JNIEnv *env, const VitekCommand *cmds, int32_t count) {
    if (count < 0) {
        count = 0;
    }
    jclass str_cls = find_string_class(env);
    if (str_cls == NULL) {
        return NULL;
    }
    jobjectArray arr = (*env)->NewObjectArray(env, (jsize)count, str_cls, NULL);
    if (arr == NULL) {
        (*env)->DeleteLocalRef(env, str_cls);
        return NULL;
    }
    for (int32_t i = 0; i < count; ++i) {
        const VitekCommand *c = &cmds[i];
        jstring item = NULL;
        if (c->kind == VITEK_CMD_MARK) {
            size_t tlen = c->text_utf8 != NULL ? strlen(c->text_utf8) : 0u;
            char *buf = (char *)malloc(tlen + 3u);
            if (buf != NULL) {
                buf[0] = 'M';
                buf[1] = ':';
                if (tlen > 0) memcpy(buf + 2, c->text_utf8, tlen);
                buf[tlen + 2] = '\0';
                item = make_jstring_utf8(env, buf);
                free(buf);
            }
        } else if (c->kind == VITEK_CMD_INSERT) {
            size_t tlen = c->text_utf8 != NULL ? strlen(c->text_utf8) : 0u;
            char *buf = (char *)malloc(tlen + 3u);
            if (buf != NULL) {
                buf[0] = 'I';
                buf[1] = ':';
                if (tlen > 0) memcpy(buf + 2, c->text_utf8, tlen);
                buf[tlen + 2] = '\0';
                item = make_jstring_utf8(env, buf);
                free(buf);
            }
        } else if (c->kind == VITEK_CMD_MOVE_CARET_LEFT) {
            char buf[64];
            snprintf(buf, sizeof(buf), "L:%u:%u", c->back_utf16, c->back_chars);
            item = make_jstring_utf8(env, buf);
        } else {
            item = make_jstring_utf8(env, "N:");
        }
        if (item != NULL) {
            (*env)->SetObjectArrayElement(env, arr, (jsize)i, item);
            (*env)->DeleteLocalRef(env, item);
        }
    }
    (*env)->DeleteLocalRef(env, str_cls);
    return arr;
}

static VitekSessionHandle *to_handle(jlong handle) {
    return (VitekSessionHandle *)(uintptr_t)handle;
}

JNIEXPORT jint JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeAbiVersion(JNIEnv *env, jclass cls) {
    (void)env;
    (void)cls;
    return (jint)vitek_core_abi_version();
}

JNIEXPORT jstring JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeCoreVersion(JNIEnv *env, jclass cls) {
    (void)cls;
    return make_jstring_utf8(env, vitek_core_version());
}

JNIEXPORT jlong JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeCreateSession(
    JNIEnv *env,
    jclass cls,
    jint input_method,
    jint tone_style,
    jboolean auto_detect,
    jboolean spell_check,
    jboolean restore_invalid,
    jboolean quick_telex_w,
    jboolean smart_typo,
    jboolean keep_english,
    jboolean shortcuts_in_en,
    jboolean auto_teencode
) {
    (void)env;
    (void)cls;
    VitekOptions opts = vitek_options_default();
    opts.input_method = (uint32_t)input_method;
    opts.tone_style = (uint32_t)tone_style;
    opts.automatically_detects_method = auto_detect ? 1u : 0u;
    opts.spell_check = spell_check ? 1u : 0u;
    opts.restore_invalid_words = restore_invalid ? 1u : 0u;
    opts.quick_telex_w = quick_telex_w ? 1u : 0u;
    opts.smart_typo_recovery = smart_typo ? 1u : 0u;
    opts.keep_english_words = keep_english ? 1u : 0u;
    opts.shortcuts_in_english_mode = shortcuts_in_en ? 1u : 0u;
    opts.auto_normalize_teencode = auto_teencode ? 1u : 0u;
    VitekSessionHandle *handle = vitek_session_create(&opts);
    return (jlong)(uintptr_t)handle;
}

JNIEXPORT void JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeDestroySession(
    JNIEnv *env,
    jclass cls,
    jlong handle
) {
    (void)env;
    (void)cls;
    vitek_session_destroy(to_handle(handle));
}

JNIEXPORT jobjectArray JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeSetVietnamese(
    JNIEnv *env,
    jclass cls,
    jlong handle,
    jboolean enabled
) {
    (void)cls;
    VitekCommand cmds[8];
    int32_t n = vitek_session_set_vietnamese(to_handle(handle), enabled ? true : false, cmds, 8);
    if (n > 8) n = 8;
    return pack_commands(env, cmds, n);
}

JNIEXPORT jboolean JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeIsVietnamese(
    JNIEnv *env,
    jclass cls,
    jlong handle
) {
    (void)env;
    (void)cls;
    return vitek_session_is_vietnamese(to_handle(handle)) ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jboolean JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeIsComposing(
    JNIEnv *env,
    jclass cls,
    jlong handle
) {
    (void)env;
    (void)cls;
    return vitek_session_is_composing(to_handle(handle)) ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jint JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeSetShortcuts(
    JNIEnv *env,
    jclass cls,
    jlong handle,
    jobjectArray abbrs,
    jobjectArray exps
) {
    (void)cls;
    if (abbrs == NULL || exps == NULL) {
        return (jint)vitek_session_set_shortcuts(to_handle(handle), NULL, NULL, 0);
    }
    jsize len = (*env)->GetArrayLength(env, abbrs);
    jsize elen = (*env)->GetArrayLength(env, exps);
    if (elen < len) len = elen;
    if (len <= 0) {
        return (jint)vitek_session_set_shortcuts(to_handle(handle), NULL, NULL, 0);
    }
    char **c_abbrs = (char **)calloc((size_t)len, sizeof(char *));
    char **c_exps = (char **)calloc((size_t)len, sizeof(char *));
    if (c_abbrs == NULL || c_exps == NULL) {
        free(c_abbrs);
        free(c_exps);
        return 0;
    }
    int32_t valid = 0;
    for (jsize i = 0; i < len; ++i) {
        jstring ja = (jstring)(*env)->GetObjectArrayElement(env, abbrs, i);
        jstring je = (jstring)(*env)->GetObjectArrayElement(env, exps, i);
        char *a = dup_jstring_utf8(env, ja);
        char *e = dup_jstring_utf8(env, je);
        if (ja != NULL) (*env)->DeleteLocalRef(env, ja);
        if (je != NULL) (*env)->DeleteLocalRef(env, je);
        if (a != NULL && e != NULL) {
            c_abbrs[valid] = a;
            c_exps[valid] = e;
            ++valid;
        } else {
            free(a);
            free(e);
        }
    }
    int32_t res = vitek_session_set_shortcuts(
        to_handle(handle),
        (const char *const *)c_abbrs,
        (const char *const *)c_exps,
        valid
    );
    for (int32_t i = 0; i < valid; ++i) {
        free(c_abbrs[i]);
        free(c_exps[i]);
    }
    free(c_abbrs);
    free(c_exps);
    return (jint)res;
}

JNIEXPORT jint JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeSetCustomEnglishWords(
    JNIEnv *env,
    jclass cls,
    jlong handle,
    jobjectArray words
) {
    (void)cls;
    if (words == NULL) {
        return (jint)vitek_session_set_custom_english_words(to_handle(handle), NULL, 0);
    }
    jsize len = (*env)->GetArrayLength(env, words);
    if (len <= 0) {
        return (jint)vitek_session_set_custom_english_words(to_handle(handle), NULL, 0);
    }
    char **c_words = (char **)calloc((size_t)len, sizeof(char *));
    if (c_words == NULL) {
        return 0;
    }
    int32_t valid = 0;
    for (jsize i = 0; i < len; ++i) {
        jstring jw = (jstring)(*env)->GetObjectArrayElement(env, words, i);
        char *w = dup_jstring_utf8(env, jw);
        if (jw != NULL) (*env)->DeleteLocalRef(env, jw);
        if (w != NULL) {
            c_words[valid++] = w;
        }
    }
    int32_t res = vitek_session_set_custom_english_words(
        to_handle(handle),
        (const char *const *)c_words,
        valid
    );
    for (int32_t i = 0; i < valid; ++i) {
        free(c_words[i]);
    }
    free(c_words);
    return (jint)res;
}

JNIEXPORT jint JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeSetVocabularyPacks(
    JNIEnv *env,
    jclass cls,
    jlong handle,
    jstring pack_ids_csv
) {
    (void)cls;
    char *c_csv = dup_jstring_utf8(env, pack_ids_csv);
    uint32_t mask = vitek_session_set_vocabulary_packs(to_handle(handle), c_csv != NULL ? c_csv : "");
    free(c_csv);
    return (jint)mask;
}

JNIEXPORT jobjectArray JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeHandleKey(
    JNIEnv *env,
    jclass cls,
    jlong handle,
    jint unicode_scalar,
    jint event_kind,
    jbooleanArray out_pass_through
) {
    (void)cls;
    bool pass = true;
    VitekCommand cmds[8];
    int32_t n = vitek_session_handle_key(
        to_handle(handle),
        (uint32_t)unicode_scalar,
        (uint32_t)event_kind,
        &pass,
        cmds,
        8
    );
    if (n > 8) n = 8;
    if (out_pass_through != NULL && (*env)->GetArrayLength(env, out_pass_through) >= 1) {
        jboolean jb = pass ? JNI_TRUE : JNI_FALSE;
        (*env)->SetBooleanArrayRegion(env, out_pass_through, 0, 1, &jb);
    }
    return pack_commands(env, cmds, n);
}

JNIEXPORT jobjectArray JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeRestoreRawKeys(
    JNIEnv *env,
    jclass cls,
    jlong handle
) {
    (void)cls;
    VitekCommand cmds[8];
    int32_t n = vitek_session_restore_raw_keys(to_handle(handle), cmds, 8);
    if (n > 8) n = 8;
    return pack_commands(env, cmds, n);
}

JNIEXPORT jobjectArray JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeFlush(
    JNIEnv *env,
    jclass cls,
    jlong handle
) {
    (void)cls;
    VitekCommand cmds[8];
    int32_t n = vitek_session_flush(to_handle(handle), cmds, 8);
    if (n > 8) n = 8;
    return pack_commands(env, cmds, n);
}

JNIEXPORT void JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeDiscard(
    JNIEnv *env,
    jclass cls,
    jlong handle
) {
    (void)env;
    (void)cls;
    vitek_session_discard(to_handle(handle));
}

JNIEXPORT jboolean JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeResume(
    JNIEnv *env,
    jclass cls,
    jlong handle,
    jstring word
) {
    (void)cls;
    char *c_word = dup_jstring_utf8(env, word);
    if (c_word == NULL) {
        return JNI_FALSE;
    }
    bool ok = vitek_session_resume(to_handle(handle), c_word);
    free(c_word);
    return ok ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jstring JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeComposition(
    JNIEnv *env,
    jclass cls,
    jlong handle
) {
    (void)cls;
    int32_t needed = vitek_session_composition(to_handle(handle), NULL, 0);
    if (needed <= 0) {
        return make_jstring_utf8(env, "");
    }
    char *buf = (char *)malloc((size_t)needed + 1u);
    if (buf == NULL) {
        return make_jstring_utf8(env, "");
    }
    (void)vitek_session_composition(to_handle(handle), buf, needed + 1);
    jstring res = make_jstring_utf8(env, buf);
    free(buf);
    return res;
}

static jobjectArray run_suggest(
    JNIEnv *env,
    jlong handle,
    jstring context,
    jstring prefix,
    jint limit,
    bool complete_phrases
) {
    jclass str_cls = find_string_class(env);
    if (limit <= 0) {
        jobjectArray empty = (*env)->NewObjectArray(env, 0, str_cls, NULL);
        (*env)->DeleteLocalRef(env, str_cls);
        return empty;
    }
    char *c_ctx = dup_jstring_utf8(env, context);
    char *c_pfx = dup_jstring_utf8(env, prefix);
    if (c_ctx == NULL) {
        free(c_pfx);
        jobjectArray empty = (*env)->NewObjectArray(env, 0, str_cls, NULL);
        (*env)->DeleteLocalRef(env, str_cls);
        return empty;
    }
    int32_t cap = limit > 32 ? 32 : (int32_t)limit;
    VitekCandidate cands[32];
    int32_t n = vitek_session_suggest_ex(
        to_handle(handle),
        c_ctx,
        c_pfx != NULL ? c_pfx : "",
        cap,
        complete_phrases,
        cands,
        cap
    );
    free(c_ctx);
    free(c_pfx);
    if (n < 0) n = 0;
    if (n > cap) n = cap;

    jobjectArray arr = (*env)->NewObjectArray(env, (jsize)n, str_cls, NULL);
    for (int32_t i = 0; i < n; ++i) {
        const VitekCandidate *c = &cands[i];
        const char *text = c->text_utf8 != NULL ? c->text_utf8 : "";
        const char *suf = c->expected_suffix_utf8 != NULL ? c->expected_suffix_utf8 : "";
        size_t need = strlen(text) + strlen(suf) + 64u;
        char *buf = (char *)malloc(need);
        if (buf != NULL) {
            snprintf(buf, need, "%s\t%s\t%u\t%d\t%d\t%u",
                     text, suf, c->source, c->score, c->replacement_utf16_len, (unsigned)c->appends_space);
            jstring js = make_jstring_utf8(env, buf);
            if (js != NULL) {
                (*env)->SetObjectArrayElement(env, arr, (jsize)i, js);
                (*env)->DeleteLocalRef(env, js);
            }
            free(buf);
        }
    }
    (*env)->DeleteLocalRef(env, str_cls);
    return arr;
}

JNIEXPORT jobjectArray JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeSuggest(
    JNIEnv *env,
    jclass cls,
    jlong handle,
    jstring context,
    jstring prefix,
    jint limit
) {
    (void)cls;
    return run_suggest(env, handle, context, prefix, limit, false);
}

JNIEXPORT jobjectArray JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeSuggestEx(
    JNIEnv *env,
    jclass cls,
    jlong handle,
    jstring context,
    jstring prefix,
    jint limit,
    jboolean complete_phrases
) {
    (void)cls;
    return run_suggest(env, handle, context, prefix, limit, complete_phrases ? true : false);
}

JNIEXPORT jstring JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeConvertText(
    JNIEnv *env,
    jclass cls,
    jstring text,
    jint mode
) {
    (void)cls;
    char *c_text = dup_jstring_utf8(env, text);
    if (c_text == NULL) {
        return make_jstring_utf8(env, "");
    }
    int32_t needed = vitek_convert_text(c_text, (uint32_t)mode, NULL, 0);
    if (needed < 0) {
        free(c_text);
        return make_jstring_utf8(env, "");
    }
    char *buf = (char *)malloc((size_t)needed + 1u);
    if (buf == NULL) {
        free(c_text);
        return make_jstring_utf8(env, "");
    }
    (void)vitek_convert_text(c_text, (uint32_t)mode, buf, needed + 1);
    free(c_text);
    jstring res = make_jstring_utf8(env, buf);
    free(buf);
    return res;
}

JNIEXPORT jboolean JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeSmartShouldCapitalize(
    JNIEnv *env,
    jclass cls,
    jstring before
) {
    (void)cls;
    char *c_before = dup_jstring_utf8(env, before);
    bool res = vitek_smart_should_capitalize(c_before != NULL ? c_before : "");
    free(c_before);
    return res ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jstring JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeSmartDoubleSpace(
    JNIEnv *env,
    jclass cls,
    jstring clause
) {
    (void)cls;
    char *c_clause = dup_jstring_utf8(env, clause);
    char buf[16];
    int32_t n = vitek_smart_double_space_punctuation(c_clause != NULL ? c_clause : "", buf, 16);
    free(c_clause);
    if (n <= 0) {
        return make_jstring_utf8(env, ". ");
    }
    return make_jstring_utf8(env, buf);
}

JNIEXPORT jboolean JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeSmartShouldSnapLeft(
    JNIEnv *env,
    jclass cls,
    jint scalar,
    jstring before
) {
    (void)cls;
    char *c_before = dup_jstring_utf8(env, before);
    bool res = vitek_smart_should_snap_left((uint32_t)scalar, c_before != NULL ? c_before : "");
    free(c_before);
    return res ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT jstring JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeInlineCalculate(
    JNIEnv *env,
    jclass cls,
    jstring expr
) {
    (void)cls;
    char *c_expr = dup_jstring_utf8(env, expr);
    if (c_expr == NULL) {
        return NULL;
    }
    char buf[64];
    int32_t n = vitek_inline_calculate(c_expr, buf, 64);
    free(c_expr);
    if (n < 0) {
        return NULL;
    }
    return make_jstring_utf8(env, buf);
}

JNIEXPORT jstring JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeValidateBackup(
    JNIEnv *env,
    jclass cls,
    jstring json
) {
    (void)cls;
    char *c_json = dup_jstring_utf8(env, json);
    if (c_json == NULL) {
        return NULL;
    }
    int32_t needed = vitek_backup_validate_and_normalize(c_json, NULL, 0);
    if (needed < 0) {
        free(c_json);
        return NULL;
    }
    char *buf = (char *)malloc((size_t)needed + 1u);
    if (buf == NULL) {
        free(c_json);
        return NULL;
    }
    (void)vitek_backup_validate_and_normalize(c_json, buf, needed + 1);
    free(c_json);
    jstring out = make_jstring_utf8(env, buf);
    free(buf);
    return out;
}

JNIEXPORT jstring JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeMergeBackup(
    JNIEnv *env,
    jclass cls,
    jstring local_json,
    jstring incoming_json
) {
    (void)cls;
    char *c_local = dup_jstring_utf8(env, local_json);
    char *c_incoming = dup_jstring_utf8(env, incoming_json);
    if (c_local == NULL || c_incoming == NULL) {
        free(c_local);
        free(c_incoming);
        return NULL;
    }
    int32_t needed = vitek_backup_merge(c_local, c_incoming, NULL, 0);
    if (needed < 0) {
        free(c_local);
        free(c_incoming);
        return NULL;
    }
    char *buf = (char *)malloc((size_t)needed + 1u);
    if (buf == NULL) {
        free(c_local);
        free(c_incoming);
        return NULL;
    }
    (void)vitek_backup_merge(c_local, c_incoming, buf, needed + 1);
    free(c_local);
    free(c_incoming);
    jstring out = make_jstring_utf8(env, buf);
    free(buf);
    return out;
}

JNIEXPORT jstring JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeEncryptBackup(
    JNIEnv *env,
    jclass cls,
    jstring json,
    jstring passphrase,
    jint iterations
) {
    (void)cls;
    char *c_json = dup_jstring_utf8(env, json);
    char *c_pass = dup_jstring_utf8(env, passphrase);
    if (c_json == NULL || c_pass == NULL) {
        free(c_json);
        free(c_pass);
        return NULL;
    }
    uint32_t iter = iterations > 0 ? (uint32_t)iterations : 0u;
    int32_t needed = vitek_backup_encrypt(c_json, c_pass, iter, NULL, 0);
    if (needed < 0) {
        free(c_json);
        free(c_pass);
        return NULL;
    }
    char *buf = (char *)malloc((size_t)needed + 1u);
    if (buf == NULL) {
        free(c_json);
        free(c_pass);
        return NULL;
    }
    (void)vitek_backup_encrypt(c_json, c_pass, iter, buf, needed + 1);
    free(c_json);
    free(c_pass);
    jstring out = make_jstring_utf8(env, buf);
    free(buf);
    return out;
}

JNIEXPORT jstring JNICALL
Java_io_github_luongbinhf_vitek_core_VitekCoreBridge_nativeDecryptBackup(
    JNIEnv *env,
    jclass cls,
    jstring envelope_json,
    jstring passphrase
) {
    (void)cls;
    char *c_env = dup_jstring_utf8(env, envelope_json);
    char *c_pass = dup_jstring_utf8(env, passphrase);
    if (c_env == NULL || c_pass == NULL) {
        free(c_env);
        free(c_pass);
        return NULL;
    }
    int32_t needed = vitek_backup_decrypt(c_env, c_pass, NULL, 0);
    if (needed < 0) {
        free(c_env);
        free(c_pass);
        return NULL;
    }
    char *buf = (char *)malloc((size_t)needed + 1u);
    if (buf == NULL) {
        free(c_env);
        free(c_pass);
        return NULL;
    }
    (void)vitek_backup_decrypt(c_env, c_pass, buf, needed + 1);
    free(c_env);
    free(c_pass);
    jstring out = make_jstring_utf8(env, buf);
    free(buf);
    return out;
}
