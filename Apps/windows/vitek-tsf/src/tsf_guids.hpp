#ifndef VITEK_TSF_GUIDS_HPP
#define VITEK_TSF_GUIDS_HPP

#include <windows.h>

// Project-authored GUIDs for viTek Windows Text Services Framework (TSF) TIP.
// LANGID 0x042A = Vietnamese (Vietnam) [vi-VN].
constexpr LANGID kVitekLangId = 0x042A;

// {7E5C4A91-2B8D-4F31-9C64-A10E5D7B2027}
static const CLSID CLSID_VitekTextService = {
    0x7e5c4a91, 0x2b8d, 0x4f31, {0x9c, 0x64, 0xa1, 0x0e, 0x5d, 0x7b, 0x20, 0x27}
};

// {4A1D92B6-8C35-4E70-B51F-0C9A3D6E2027}
static const GUID GUID_VitekProfile = {
    0x4a1d92b6, 0x8c35, 0x4e70, {0xb5, 0x1f, 0x0c, 0x9a, 0x3d, 0x6e, 0x20, 0x27}
};

// {9B3E17C4-5D20-4A86-8E42-6F7B1C9D2027}
static const GUID GUID_VitekLangBarItem = {
    0x9b3e17c4, 0x5d20, 0x4a86, {0x8e, 0x42, 0x6f, 0x7b, 0x1c, 0x9d, 0x20, 0x27}
};

#endif // VITEK_TSF_GUIDS_HPP
