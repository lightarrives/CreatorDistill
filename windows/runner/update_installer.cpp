#include "update_installer.h"

#include <windows.h>
#include <bcrypt.h>
#include <shellapi.h>

#include <array>
#include <filesystem>
#include <regex>
#include <string>

// Dart has checked the signed descriptor. Keep the installer locked against
// replacement from this second hash check through process creation.
namespace {
bool MatchesDigest(HANDLE file, const std::string& expected) {
  BCRYPT_ALG_HANDLE algorithm = nullptr;
  if (!BCRYPT_SUCCESS(BCryptOpenAlgorithmProvider(
          &algorithm, BCRYPT_SHA256_ALGORITHM, nullptr, 0))) return false;
  BCRYPT_HASH_HANDLE hash = nullptr;
  bool ok = BCRYPT_SUCCESS(BCryptCreateHash(algorithm, &hash, nullptr, 0,
                                              nullptr, 0, 0));
  std::array<BYTE, 65536> buffer{};
  while (ok) {
    DWORD bytes = 0;
    ok = ReadFile(file, buffer.data(), static_cast<DWORD>(buffer.size()),
                  &bytes, nullptr) != FALSE;
    if (!ok || !bytes) break;
    ok = BCRYPT_SUCCESS(BCryptHashData(hash, buffer.data(), bytes, 0));
  }
  BYTE digest[32]{};
  ok = ok && BCRYPT_SUCCESS(BCryptFinishHash(hash, digest, sizeof(digest), 0));
  if (hash) BCryptDestroyHash(hash);
  BCryptCloseAlgorithmProvider(algorithm, 0);
  if (!ok) return false;
  constexpr char hex[] = "0123456789abcdef";
  std::string actual;
  for (const auto value : digest) {
    actual += hex[value >> 4];
    actual += hex[value & 15];
  }
  return actual == expected;
}
}  // namespace

bool StartCreatorUpdate(const flutter::EncodableValue* arguments) {
  if (!arguments) return false;
  const auto* args = std::get_if<flutter::EncodableMap>(arguments);
  if (!args) return false;
  const auto path = args->find(flutter::EncodableValue("path"));
  const auto sha = args->find(flutter::EncodableValue("sha256"));
  if (path == args->end() || sha == args->end()) return false;
  const auto* text = std::get_if<std::string>(&path->second);
  const auto* digest = std::get_if<std::string>(&sha->second);
  if (!text || !digest || digest->size() != 64) return false;
  const auto file = std::filesystem::u8path(*text);
  if (!file.is_absolute() || file.parent_path().filename() != L"CreatorDistillUpdates" ||
      !std::regex_match(file.filename().wstring(), std::wregex(
          LR"(CreatorDistill_[0-9]+\.[0-9]+\.[0-9]+_windows_x64\.exe)"))) return false;
  const HANDLE locked = CreateFileW(file.c_str(), GENERIC_READ, FILE_SHARE_READ,
      nullptr, OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (locked == INVALID_HANDLE_VALUE) return false;
  bool started = false;
  if (MatchesDigest(locked, *digest)) {
    SHELLEXECUTEINFOW info{};
    info.cbSize = sizeof(info);
    info.fMask = SEE_MASK_NOASYNC | SEE_MASK_FLAG_NO_UI;
    info.lpVerb = L"open";
    info.lpFile = file.c_str();
    info.lpParameters = L"/SILENT /NORESTART /NORESTARTAPPLICATIONS /CREATORUPDATE=1";
    info.nShow = SW_SHOWNORMAL;
    started = ShellExecuteExW(&info) != FALSE;
  }
  CloseHandle(locked);
  return started;
}
