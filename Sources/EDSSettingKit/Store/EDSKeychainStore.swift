//
//  EDSKeychainStore.swift
//  EDSSettingKit
//
//  Keychain 参考实现（P1）。
//
//  参考了 MySwiftAppTools 的 `KeychainTools`：
//  - `service + account` 的寻址模型；
//  - 删除时把 `errSecItemNotFound` 当成成功；
//  - 默认 `kSecAttrAccessibleAfterFirstUnlock`。
//
//  与它刻意不同的地方（都是被 store 契约逼出来的）：
//  - 返回 `throws` 而不是 `Bool` / `String?`：能区分"没有值"和"读失败"；
//  - 先 `SecItemUpdate`，只有 `errSecItemNotFound` 才 `SecItemAdd`；不做"先删再存"；
//  - 实例级配置，没有全局可变 `defaultService`；
//  - 支持 access group 与数据保护 keychain；
//  - 四种值类型都编码，不只是 String。
//

import Foundation
import Security

// MARK: - 错误

public struct EDSKeychainError: Error, LocalizedError, Equatable {
    public let status: OSStatus
    public let operation: String

    public init(status: OSStatus, operation: String) {
        self.status = status
        self.operation = operation
    }

    public var errorDescription: String? {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
        return "Keychain \(operation) 失败：\(message)"
    }
}

// MARK: - 后端（可替换，便于测试）

protocol EDSKeychainBackend: AnyObject {
    func read(service: String, account: String, accessGroup: String?) throws -> Data?
    func write(
        _ data: Data,
        service: String,
        account: String,
        accessGroup: String?,
        accessibility: CFString
    ) throws
    func delete(service: String, account: String, accessGroup: String?) throws
}

// MARK: - Security 后端

final class EDSKeychainSecurityBackend: EDSKeychainBackend {
    func read(service: String, account: String, accessGroup: String?) throws -> Data? {
        var query = baseQuery(service: service, account: account, accessGroup: accessGroup)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else {
            throw EDSKeychainError(status: status, operation: "读取")
        }
        return item as? Data
    }

    func write(
        _ data: Data,
        service: String,
        account: String,
        accessGroup: String?,
        accessibility: CFString
    ) throws {
        let query = baseQuery(service: service, account: account, accessGroup: accessGroup)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: accessibility,
        ]

        // 先尝试更新；只有"没有这个 item"才新增。避免"先删再存"造成的短暂缺失。
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else {
            throw EDSKeychainError(status: updateStatus, operation: "更新")
        }

        var addQuery = query
        addQuery.merge(attributes) { _, new in new }
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw EDSKeychainError(status: addStatus, operation: "新增")
        }
    }

    func delete(service: String, account: String, accessGroup: String?) throws {
        let query = baseQuery(service: service, account: account, accessGroup: accessGroup)
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw EDSKeychainError(status: status, operation: "删除")
        }
    }

    private func baseQuery(
        service: String,
        account: String,
        accessGroup: String?
    ) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            // macOS / Catalyst 上走数据保护 keychain，避免旧登录钥匙串的交互。
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }
}

// MARK: - Store

/// Keychain 后端。只承载 `.stored` 地址；四种值类型按前缀编码。
public final class EDSKeychainStore: EDSSettingStore {

    public struct Configuration {
        public let service: String
        public let accessGroup: String?
        public let accessibility: CFString

        public init(
            service: String,
            accessGroup: String? = nil,
            accessibility: CFString = kSecAttrAccessibleAfterFirstUnlock
        ) {
            self.service = service
            self.accessGroup = accessGroup
            self.accessibility = accessibility
        }
    }

    private let configuration: Configuration
    private let backend: EDSKeychainBackend

    public convenience init(configuration: Configuration) {
        self.init(configuration: configuration, backend: EDSKeychainSecurityBackend())
    }

    public convenience init(
        service: String = Bundle.main.bundleIdentifier ?? "EDSSettingKit",
        accessGroup: String? = nil
    ) {
        self.init(configuration: Configuration(service: service, accessGroup: accessGroup))
    }

    init(configuration: Configuration, backend: EDSKeychainBackend) {
        self.configuration = configuration
        self.backend = backend
    }

    // MARK: EDSSettingStore

    public func readRaw(_ address: EDSSettingAddress) throws -> EDSSettingStoredValue? {
        let (service, account) = try resolve(address)
        guard let data = try backend.read(
            service: service,
            account: account,
            accessGroup: configuration.accessGroup
        ) else {
            return nil
        }
        return try Self.decode(data)
    }

    public func writeRaw(_ value: EDSSettingStoredValue, to address: EDSSettingAddress) throws {
        let (service, account) = try resolve(address)
        try backend.write(
            Self.encode(value),
            service: service,
            account: account,
            accessGroup: configuration.accessGroup,
            accessibility: configuration.accessibility
        )
    }

    public func remove(at address: EDSSettingAddress) throws {
        let (service, account) = try resolve(address)
        try backend.delete(
            service: service,
            account: account,
            accessGroup: configuration.accessGroup
        )
    }

    public func commitBatch(_ changes: [EDSSettingErasedChange]) throws {
        // Keychain 没有批量事务；逐条写，失败即抛出，回滚由 session 负责。
        for change in changes {
            if let value = change.value {
                try writeRaw(value, to: change.address)
            } else {
                try remove(at: change.address)
            }
        }
    }

    // MARK: 地址映射

    /// `.standard` 直接用 name；其它 store 用 `store::name` 做 account，避免不同域撞名。
    private func resolve(_ address: EDSSettingAddress) throws -> (service: String, account: String) {
        guard case .stored(let store, let name) = address else {
            throw EDSSettingError.unsupported("Keychain 不能承载 computed 地址")
        }
        let account = store == .standard ? name : "\(store.rawValue)::\(name)"
        return (configuration.service, account)
    }

    // MARK: 编解码

    static func encode(_ value: EDSSettingStoredValue) -> Data {
        let text: String
        switch value {
        case .bool(let bool): text = "b:\(bool ? 1 : 0)"
        case .int(let int): text = "i:\(int)"
        case .double(let double): text = "d:\(double)"
        case .string(let string): text = "s:\(string)"
        }
        return Data(text.utf8)
    }

    static func decode(_ data: Data) throws -> EDSSettingStoredValue {
        guard let text = String(data: data, encoding: .utf8), let separator = text.firstIndex(of: ":") else {
            throw EDSKeychainError(status: errSecDecode, operation: "解码")
        }
        let prefix = text[text.startIndex..<separator]
        let body = String(text[text.index(after: separator)...])

        switch prefix {
        case "b":
            guard let value = Int(body) else { throw EDSKeychainError(status: errSecDecode, operation: "解码") }
            return .bool(value != 0)
        case "i":
            guard let value = Int(body) else { throw EDSKeychainError(status: errSecDecode, operation: "解码") }
            return .int(value)
        case "d":
            guard let value = Double(body) else { throw EDSKeychainError(status: errSecDecode, operation: "解码") }
            return .double(value)
        case "s":
            return .string(body)
        default:
            throw EDSKeychainError(status: errSecDecode, operation: "解码")
        }
    }
}
