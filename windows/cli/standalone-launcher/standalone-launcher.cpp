#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <bcrypt.h>
#include <knownfolders.h>
#include <wincrypt.h>
#include <mscat.h>
#include <shellapi.h>
#include <shlobj.h>
#include <softpub.h>
#include <wintrust.h>

#include <algorithm>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <optional>
#include <regex>
#include <sstream>
#include <string>
#include <vector>

#pragma comment(lib, "bcrypt.lib")
#pragma comment(lib, "crypt32.lib")
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "wintrust.lib")

namespace fs = std::filesystem;

namespace {

constexpr wchar_t kManifestName[] = L"standalone-tools-manifest.json";
constexpr wchar_t kCatalogName[] = L"standalone-tools.cat";
constexpr wchar_t kRuntimeRelativePath[] = L"runtime\\pwsh\\pwsh.exe";
constexpr wchar_t kDiagnosticsOption[] = L"--sps-launcher-diagnostics";

std::string ToUtf8(const std::wstring& value) {
    if (value.empty()) {
        return {};
    }
    const int size = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, value.data(),
        static_cast<int>(value.size()), nullptr, 0, nullptr, nullptr);
    if (size <= 0) {
        throw std::runtime_error("Unable to convert a Windows path to UTF-8.");
    }
    std::string result(static_cast<size_t>(size), '\0');
    WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, value.data(),
        static_cast<int>(value.size()), result.data(), size, nullptr, nullptr);
    return result;
}

std::wstring FromUtf8(const std::string& value) {
    if (value.empty()) {
        return {};
    }
    const int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
        static_cast<int>(value.size()), nullptr, 0);
    if (size <= 0) {
        throw std::runtime_error("The standalone manifest is not valid UTF-8.");
    }
    std::wstring result(static_cast<size_t>(size), L'\0');
    MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
        static_cast<int>(value.size()), result.data(), size);
    return result;
}

std::string ReadFile(const fs::path& path) {
    std::ifstream stream(path, std::ios::binary);
    if (!stream) {
        throw std::runtime_error("Unable to read " + ToUtf8(path.wstring()));
    }
    return {std::istreambuf_iterator<char>(stream), std::istreambuf_iterator<char>()};
}

std::string JsonUnescape(const std::string& value) {
    std::string result;
    result.reserve(value.size());
    for (size_t index = 0; index < value.size(); ++index) {
        if (value[index] != '\\' || index + 1 >= value.size()) {
            result.push_back(value[index]);
            continue;
        }
        const char escaped = value[++index];
        switch (escaped) {
        case '"': result.push_back('"'); break;
        case '\\': result.push_back('\\'); break;
        case '/': result.push_back('/'); break;
        case 'b': result.push_back('\b'); break;
        case 'f': result.push_back('\f'); break;
        case 'n': result.push_back('\n'); break;
        case 'r': result.push_back('\r'); break;
        case 't': result.push_back('\t'); break;
        default: throw std::runtime_error("Unsupported escape sequence in standalone manifest.");
        }
    }
    return result;
}

std::optional<std::string> JsonString(const std::string& json, const std::string& key) {
    const std::regex pattern("\\\"" + key + "\\\"\\s*:\\s*\\\"((?:\\\\.|[^\\\"])*)\\\"");
    std::smatch match;
    if (!std::regex_search(json, match, pattern)) {
        return std::nullopt;
    }
    return JsonUnescape(match[1].str());
}

bool JsonBoolean(const std::string& json, const std::string& key, bool defaultValue = false) {
    const std::regex pattern("\\\"" + key + "\\\"\\s*:\\s*(true|false)", std::regex::icase);
    std::smatch match;
    if (!std::regex_search(json, match, pattern)) {
        return defaultValue;
    }
    std::string value = match[1].str();
    std::transform(value.begin(), value.end(), value.begin(), [](unsigned char character) {
        return static_cast<char>(std::tolower(character));
    });
    return value == "true";
}

std::string JsonEscape(const std::string& value) {
    std::string result;
    result.reserve(value.size() + 16);
    for (const char character : value) {
        switch (character) {
        case '\\': result += "\\\\"; break;
        case '"': result += "\\\""; break;
        case '\n': result += "\\n"; break;
        case '\r': result += "\\r"; break;
        case '\t': result += "\\t"; break;
        default: result.push_back(character); break;
        }
    }
    return result;
}

bool EqualIgnoreCase(const std::string& left, const std::string& right) {
    return left.size() == right.size() && std::equal(left.begin(), left.end(), right.begin(),
        [](unsigned char first, unsigned char second) { return std::tolower(first) == std::tolower(second); });
}

fs::path ExecutablePath() {
    std::vector<wchar_t> buffer(32768);
    const DWORD length = GetModuleFileNameW(nullptr, buffer.data(), static_cast<DWORD>(buffer.size()));
    if (length == 0 || length >= buffer.size()) {
        throw std::runtime_error("Unable to resolve the launcher executable path.");
    }
    return fs::weakly_canonical(fs::path(std::wstring(buffer.data(), length)));
}

fs::path FindPackageRoot(const fs::path& executablePath) {
    fs::path current = executablePath.parent_path();
    while (!current.empty()) {
        if (fs::is_regular_file(current / kManifestName) && fs::is_regular_file(current / kRuntimeRelativePath)) {
            return fs::weakly_canonical(current);
        }
        const fs::path parent = current.parent_path();
        if (parent == current) {
            break;
        }
        current = parent;
    }
    throw std::runtime_error("Unable to locate standalone-tools-manifest.json and runtime\\pwsh\\pwsh.exe above the launcher.");
}

std::vector<BYTE> CatalogHash(const fs::path& path) {
    HCATADMIN administrator = nullptr;
    if (!CryptCATAdminAcquireContext2(&administrator, nullptr, BCRYPT_SHA256_ALGORITHM, nullptr, 0)) {
        throw std::runtime_error("Unable to initialize SHA-256 catalog hashing.");
    }

    HANDLE file = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
        FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file == INVALID_HANDLE_VALUE) {
        CryptCATAdminReleaseContext(administrator, 0);
        throw std::runtime_error("Unable to open package file for hashing: " + ToUtf8(path.wstring()));
    }

    DWORD hashSize = 0;
    if (!CryptCATAdminCalcHashFromFileHandle2(administrator, file, &hashSize, nullptr, 0) || hashSize == 0) {
        CloseHandle(file);
        CryptCATAdminReleaseContext(administrator, 0);
        throw std::runtime_error("Unable to size a package file hash: " + ToUtf8(path.wstring()));
    }
    std::vector<BYTE> hash(hashSize);
    if (!CryptCATAdminCalcHashFromFileHandle2(administrator, file, &hashSize, hash.data(), 0)) {
        CloseHandle(file);
        CryptCATAdminReleaseContext(administrator, 0);
        throw std::runtime_error("Unable to hash a package file: " + ToUtf8(path.wstring()));
    }
    hash.resize(hashSize);
    CloseHandle(file);
    CryptCATAdminReleaseContext(administrator, 0);
    return hash;
}

std::vector<BYTE> RawSha256(const fs::path& path) {
    HCRYPTPROV provider = 0;
    HCRYPTHASH hashHandle = 0;
    HANDLE file = INVALID_HANDLE_VALUE;
    if (!CryptAcquireContextW(&provider, nullptr, nullptr, PROV_RSA_AES, CRYPT_VERIFYCONTEXT) ||
        !CryptCreateHash(provider, CALG_SHA_256, 0, 0, &hashHandle)) {
        if (provider) CryptReleaseContext(provider, 0);
        throw std::runtime_error("Unable to initialize raw SHA-256 hashing.");
    }
    file = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING,
        FILE_ATTRIBUTE_NORMAL | FILE_FLAG_SEQUENTIAL_SCAN, nullptr);
    if (file == INVALID_HANDLE_VALUE) {
        CryptDestroyHash(hashHandle);
        CryptReleaseContext(provider, 0);
        throw std::runtime_error("Unable to open package file for raw hashing: " + ToUtf8(path.wstring()));
    }

    std::vector<BYTE> buffer(64 * 1024);
    DWORD bytesRead = 0;
    while (::ReadFile(file, buffer.data(), static_cast<DWORD>(buffer.size()), &bytesRead, nullptr) && bytesRead > 0) {
        if (!CryptHashData(hashHandle, buffer.data(), bytesRead, 0)) {
            CloseHandle(file);
            CryptDestroyHash(hashHandle);
            CryptReleaseContext(provider, 0);
            throw std::runtime_error("Unable to hash package file bytes: " + ToUtf8(path.wstring()));
        }
    }
    if (GetLastError() != ERROR_SUCCESS && bytesRead != 0) {
        CloseHandle(file);
        CryptDestroyHash(hashHandle);
        CryptReleaseContext(provider, 0);
        throw std::runtime_error("Unable to read package file bytes: " + ToUtf8(path.wstring()));
    }

    DWORD hashSize = 0;
    DWORD hashSizeLength = sizeof(hashSize);
    CryptGetHashParam(hashHandle, HP_HASHSIZE, reinterpret_cast<BYTE*>(&hashSize), &hashSizeLength, 0);
    std::vector<BYTE> hash(hashSize);
    if (!CryptGetHashParam(hashHandle, HP_HASHVAL, hash.data(), &hashSize, 0)) {
        CloseHandle(file);
        CryptDestroyHash(hashHandle);
        CryptReleaseContext(provider, 0);
        throw std::runtime_error("Unable to finish package file hashing.");
    }
    hash.resize(hashSize);
    CloseHandle(file);
    CryptDestroyHash(hashHandle);
    CryptReleaseContext(provider, 0);
    return hash;
}

std::string HexLower(const std::vector<BYTE>& bytes) {
    static constexpr char digits[] = "0123456789abcdef";
    std::string result;
    result.reserve(bytes.size() * 2);
    for (BYTE byte : bytes) {
        result.push_back(digits[(byte >> 4) & 0x0f]);
        result.push_back(digits[byte & 0x0f]);
    }
    return result;
}

std::wstring HexUpper(const std::vector<BYTE>& bytes) {
    static constexpr wchar_t digits[] = L"0123456789ABCDEF";
    std::wstring result;
    result.reserve(bytes.size() * 2);
    for (BYTE byte : bytes) {
        result.push_back(digits[(byte >> 4) & 0x0f]);
        result.push_back(digits[byte & 0x0f]);
    }
    return result;
}

void RequireCatalogMember(const fs::path& catalogPath, const fs::path& memberPath) {
    const std::vector<BYTE> hash = CatalogHash(memberPath);
    std::wstring tag = HexUpper(hash);
    HANDLE catalog = CryptCATOpen(const_cast<LPWSTR>(catalogPath.c_str()), 0, 0, 0, 0);
    if (catalog == INVALID_HANDLE_VALUE) {
        throw std::runtime_error("Unable to open standalone-tools.cat.");
    }
    CRYPTCATMEMBER* member = CryptCATGetMemberInfo(catalog, tag.data());
    CryptCATClose(catalog);
    if (member == nullptr) {
        throw std::runtime_error("Package integrity validation failed for " + ToUtf8(memberPath.wstring()));
    }
}

bool VerifyTrustedSignature(const fs::path& path) {
    WINTRUST_FILE_INFO fileInfo{};
    fileInfo.cbStruct = sizeof(fileInfo);
    fileInfo.pcwszFilePath = path.c_str();

    WINTRUST_DATA trustData{};
    trustData.cbStruct = sizeof(trustData);
    trustData.dwUIChoice = WTD_UI_NONE;
    trustData.fdwRevocationChecks = WTD_REVOKE_NONE;
    trustData.dwUnionChoice = WTD_CHOICE_FILE;
    trustData.pFile = &fileInfo;
    trustData.dwStateAction = WTD_STATEACTION_VERIFY;
    trustData.dwProvFlags = WTD_SAFER_FLAG;

    GUID policy = WINTRUST_ACTION_GENERIC_VERIFY_V2;
    const LONG status = WinVerifyTrust(nullptr, &policy, &trustData);
    trustData.dwStateAction = WTD_STATEACTION_CLOSE;
    WinVerifyTrust(nullptr, &policy, &trustData);
    return status == ERROR_SUCCESS;
}

std::string FindToolObject(const std::string& manifest, const std::string& expectedExePath) {
    const std::regex exePattern("\\\"exePath\\\"\\s*:\\s*\\\"((?:\\\\.|[^\\\"])*)\\\"");
    for (std::sregex_iterator iterator(manifest.begin(), manifest.end(), exePattern), end; iterator != end; ++iterator) {
        if (!EqualIgnoreCase(JsonUnescape((*iterator)[1].str()), expectedExePath)) {
            continue;
        }
        const size_t position = static_cast<size_t>(iterator->position());
        const size_t objectStart = manifest.rfind('{', position);
        const size_t objectEnd = manifest.find('}', position);
        if (objectStart == std::string::npos || objectEnd == std::string::npos) {
            break;
        }
        return manifest.substr(objectStart, objectEnd - objectStart + 1);
    }
    throw std::runtime_error("The launcher path does not match a standalone manifest entry: " + expectedExePath);
}

void RequireHash(const fs::path& path, const std::string& expectedHash, const char* label) {
    const std::string actualHash = HexLower(RawSha256(path));
    if (!EqualIgnoreCase(actualHash, expectedHash)) {
        throw std::runtime_error(std::string(label) + " SHA-256 does not match the standalone manifest.");
    }
}

std::wstring QuoteArgument(const std::wstring& value) {
    if (!value.empty() && value.find_first_of(L" \t\n\v\"") == std::wstring::npos) {
        return value;
    }
    std::wstring result = L"\"";
    size_t backslashes = 0;
    for (const wchar_t character : value) {
        if (character == L'\\') {
            ++backslashes;
            continue;
        }
        if (character == L'"') {
            result.append(backslashes * 2 + 1, L'\\');
            result.push_back(L'"');
            backslashes = 0;
            continue;
        }
        result.append(backslashes, L'\\');
        backslashes = 0;
        result.push_back(character);
    }
    result.append(backslashes * 2, L'\\');
    result.push_back(L'"');
    return result;
}

std::wstring LocalOutputRoot() {
    DWORD required = GetEnvironmentVariableW(L"LOCALAPPDATA", nullptr, 0);
    std::wstring localAppData;
    if (required > 1) {
        std::vector<wchar_t> buffer(required);
        GetEnvironmentVariableW(L"LOCALAPPDATA", buffer.data(), required);
        localAppData.assign(buffer.data());
    } else {
        PWSTR knownPath = nullptr;
        if (FAILED(SHGetKnownFolderPath(FOLDERID_LocalAppData, KF_FLAG_DEFAULT, nullptr, &knownPath))) {
            throw std::runtime_error("Unable to resolve Local AppData for SPS_OUTPUT_ROOT.");
        }
        localAppData.assign(knownPath);
        CoTaskMemFree(knownPath);
    }
    return (fs::path(localAppData) / L"SuperpowerShell" / L"output").wstring();
}

BOOL WINAPI IgnoreParentControlEvent(DWORD) {
    return TRUE;
}

void WriteUtf8Stdout(const std::string& value) {
    DWORD written = 0;
    HANDLE output = GetStdHandle(STD_OUTPUT_HANDLE);
    WriteFile(output, value.data(), static_cast<DWORD>(value.size()), &written, nullptr);
}

int Run(int argc, wchar_t* argv[]) {
    const fs::path executablePath = ExecutablePath();
    const fs::path packageRoot = FindPackageRoot(executablePath);
    const fs::path manifestPath = packageRoot / kManifestName;
    const fs::path catalogPath = packageRoot / kCatalogName;
    const fs::path runtimePath = packageRoot / kRuntimeRelativePath;
    const fs::path toolRuntimePath = packageRoot / L"script-style" / L"tool-runtime.ps1";
    if (!fs::is_regular_file(catalogPath)) {
        throw std::runtime_error("Standalone package catalog is missing: standalone-tools.cat");
    }

    std::string relativeExe = ToUtf8(fs::relative(executablePath, packageRoot).generic_wstring());
    const std::string manifest = ReadFile(manifestPath);
    const std::string toolObject = FindToolObject(manifest, relativeExe);
    const std::string toolName = JsonString(toolObject, "name").value_or("");
    const std::string scriptRelative = JsonString(toolObject, "scriptPath").value_or("");
    const std::string scriptHash = JsonString(toolObject, "sourceSha256").value_or("");
    const std::string launcherHash = JsonString(toolObject, "launcherSha256").value_or("");
    const std::string runtimeHash = JsonString(manifest, "runtimeExecutableSha256").value_or("");
    if (toolName.empty() || scriptRelative.empty() || scriptHash.empty() || launcherHash.empty() || runtimeHash.empty()) {
        throw std::runtime_error("The matching standalone manifest entry is incomplete.");
    }

    const fs::path scriptPath = fs::weakly_canonical(packageRoot / FromUtf8(scriptRelative));
    const std::wstring rootPrefix = packageRoot.wstring() + fs::path::preferred_separator;
    if (scriptPath.wstring().rfind(rootPrefix, 0) != 0 || !fs::is_regular_file(scriptPath)) {
        throw std::runtime_error("The matching script is missing or outside the standalone package.");
    }
    if (_wcsicmp(executablePath.stem().c_str(), scriptPath.stem().c_str()) != 0 ||
        !EqualIgnoreCase(ToUtf8(executablePath.stem().wstring()), toolName)) {
        throw std::runtime_error("Launcher filename, script filename, and manifest tool name do not match.");
    }

    RequireCatalogMember(catalogPath, manifestPath);
    RequireCatalogMember(catalogPath, executablePath);
    RequireCatalogMember(catalogPath, scriptPath);
    RequireCatalogMember(catalogPath, runtimePath);
    RequireCatalogMember(catalogPath, toolRuntimePath);
    for (const auto* support : {L"branding.ps1", L"extension-runtime.ps1", L"cloud-inventory.ps1", L"local-investigation.ps1"}) {
        RequireCatalogMember(catalogPath, packageRoot / L"script-style" / support);
    }
    for (const auto* support : {L"SuperpowerShell.Peripherals.psd1", L"SuperpowerShell.Peripherals.psm1"}) {
        RequireCatalogMember(catalogPath, packageRoot / L"windows" / L"peripherals" / support);
    }
    RequireHash(executablePath, launcherHash, "Launcher");
    RequireHash(scriptPath, scriptHash, "Script");
    RequireHash(runtimePath, runtimeHash, "Portable PowerShell runtime");

    const bool releaseReady = JsonBoolean(manifest, "releaseReady");
    const bool launcherTrusted = VerifyTrustedSignature(executablePath);
    if (releaseReady != launcherTrusted) {
        throw std::runtime_error("Launcher signature state does not match the standalone release manifest.");
    }
    if (releaseReady && (!VerifyTrustedSignature(catalogPath) || !VerifyTrustedSignature(runtimePath))) {
        throw std::runtime_error("Release signature validation failed for the package catalog or portable PowerShell runtime.");
    }

    bool diagnostics = false;
    for (int index = 1; index < argc; ++index) {
        if (_wcsicmp(argv[index], kDiagnosticsOption) == 0) {
            if (argc != 2) {
                throw std::runtime_error("--sps-launcher-diagnostics must be used by itself.");
            }
            diagnostics = true;
        }
    }
    if (diagnostics) {
        const std::string packageVersion = JsonString(manifest, "version").value_or("");
        const std::string runtimeVersion = JsonString(manifest, "runtimeVersion").value_or("");
        std::ostringstream json;
        json << "{\"schemaVersion\":1,\"tool\":\"" << JsonEscape(toolName)
             << "\",\"packageVersion\":\"" << JsonEscape(packageVersion)
             << "\",\"runtimeVersion\":\"" << JsonEscape(runtimeVersion)
             << "\",\"packageRoot\":\"" << JsonEscape(ToUtf8(packageRoot.wstring()))
             << "\",\"scriptPath\":\"" << JsonEscape(ToUtf8(scriptPath.wstring()))
             << "\",\"runtimePath\":\"" << JsonEscape(ToUtf8(runtimePath.wstring()))
             << "\",\"releaseReady\":" << (releaseReady ? "true" : "false") << "}\n";
        WriteUtf8Stdout(json.str());
        return 0;
    }

    std::wstring outputRoot;
    DWORD outputLength = GetEnvironmentVariableW(L"SPS_OUTPUT_ROOT", nullptr, 0);
    if (outputLength > 1) {
        std::vector<wchar_t> buffer(outputLength);
        GetEnvironmentVariableW(L"SPS_OUTPUT_ROOT", buffer.data(), outputLength);
        outputRoot.assign(buffer.data());
        if (!fs::path(outputRoot).is_absolute()) {
            throw std::runtime_error("A caller-provided SPS_OUTPUT_ROOT must be an absolute path.");
        }
        outputRoot = fs::weakly_canonical(fs::path(outputRoot)).wstring();
    } else {
        outputRoot = LocalOutputRoot();
    }
    if (!SetEnvironmentVariableW(L"SPS_PACKAGED_ROOT", packageRoot.c_str()) ||
        !SetEnvironmentVariableW(L"SPS_TOOL_NAME", FromUtf8(toolName).c_str()) ||
        !SetEnvironmentVariableW(L"SPS_OUTPUT_ROOT", outputRoot.c_str())) {
        throw std::runtime_error("Unable to establish the standalone tool environment.");
    }

    std::vector<std::wstring> arguments{
        runtimePath.wstring(), L"-NoLogo", L"-NoProfile", L"-ExecutionPolicy", L"Bypass",
        L"-File", scriptPath.wstring()
    };
    for (int index = 1; index < argc; ++index) {
        arguments.emplace_back(argv[index]);
    }
    std::wstring commandLine;
    for (const std::wstring& argument : arguments) {
        if (!commandLine.empty()) {
            commandLine.push_back(L' ');
        }
        commandLine += QuoteArgument(argument);
    }
    std::vector<wchar_t> mutableCommand(commandLine.begin(), commandLine.end());
    mutableCommand.push_back(L'\0');

    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION process{};
    SetConsoleCtrlHandler(IgnoreParentControlEvent, TRUE);
    if (!CreateProcessW(runtimePath.c_str(), mutableCommand.data(), nullptr, nullptr, TRUE, 0,
        nullptr, packageRoot.c_str(), &startup, &process)) {
        SetConsoleCtrlHandler(IgnoreParentControlEvent, FALSE);
        throw std::runtime_error("Unable to start the portable PowerShell runtime. Win32 error " + std::to_string(GetLastError()));
    }

    CloseHandle(process.hThread);
    WaitForSingleObject(process.hProcess, INFINITE);
    DWORD exitCode = 1;
    GetExitCodeProcess(process.hProcess, &exitCode);
    CloseHandle(process.hProcess);
    SetConsoleCtrlHandler(IgnoreParentControlEvent, FALSE);
    return static_cast<int>(exitCode);
}

} // namespace

int wmain(int argc, wchar_t* argv[]) {
    try {
        return Run(argc, argv);
    } catch (const std::exception& error) {
        std::cerr << "Superpower Shell launcher error: " << error.what() << std::endl;
        return 70;
    }
}
