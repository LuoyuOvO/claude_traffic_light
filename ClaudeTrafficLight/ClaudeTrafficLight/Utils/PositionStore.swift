import AppKit
import Foundation

/// 指示条位置持久化工具
///
/// 使用 UserDefaults 存储和恢复每个会话指示条的窗口位置。
/// 支持按 sessionId 保存、加载、删除位置，以及清空全部位置数据。
///
/// - author: Claude
/// - date: 2026-06-05
class PositionStore {

    // MARK: - 属性

    /// UserDefaults 实例，便于测试时注入
    private let defaults: UserDefaults

    /// 存储位置数据的 key
    private let storageKey: String

    // MARK: - 初始化

    /// 初始化 PositionStore
    ///
    /// - Parameters:
    ///   - defaults: UserDefaults 实例，默认为 .standard
    ///   - storageKey: 存储位置的 key，默认为 AppConstants 中定义的 key
    init(
        defaults: UserDefaults = .standard,
        storageKey: String = AppConstants.UserDefaultsKeys.indicatorPositions
    ) {
        // 赋值 UserDefaults 实例
        self.defaults = defaults
        // 赋值存储 key
        self.storageKey = storageKey
    }

    // MARK: - 公开方法

    /// 保存指定会话的指示条位置
    ///
    /// 将位置以 [x, y] 数组形式存入 UserDefaults，key 为 sessionId。
    ///
    /// - Parameters:
    ///   - position: 要保存的窗口位置（NSPoint）
    ///   - sessionId: 会话唯一标识
    func save(position: NSPoint, for sessionId: String) {
        // 加载全部已有位置数据
        var positions = loadAll()
        // 将当前位置转为 [x, y] 数组存储
        positions[sessionId] = [position.x, position.y]
        // 写回 UserDefaults
        defaults.set(positions, forKey: storageKey)
    }

    /// 加载指定会话的指示条位置
    ///
    /// - Parameter sessionId: 会话唯一标识
    /// - Returns: 对应的 NSPoint 位置，若不存在或格式异常则返回 nil
    func load(for sessionId: String) -> NSPoint? {
        // 加载全部位置数据
        let positions = loadAll()
        // 检查该 sessionId 是否存在且坐标数组长度为 2
        guard let coords = positions[sessionId], coords.count == 2 else { return nil }
        // 将 [x, y] 数组转回 NSPoint
        return NSPoint(x: coords[0], y: coords[1])
    }

    /// 删除指定会话的指示条位置
    ///
    /// - Parameter sessionId: 会话唯一标识
    func remove(for sessionId: String) {
        // 加载全部位置数据
        var positions = loadAll()
        // 移除目标 sessionId 的位置记录
        positions.removeValue(forKey: sessionId)
        // 写回 UserDefaults
        defaults.set(positions, forKey: storageKey)
    }

    /// 清空所有会话的指示条位置
    func clearAll() {
        // 直接移除整个存储 key
        defaults.removeObject(forKey: storageKey)
    }

    // MARK: - 私有方法

    /// 加载全部已存储的位置数据
    ///
    /// - Returns: 以 sessionId 为 key、[x, y] 数组为 value 的字典
    private func loadAll() -> [String: [CGFloat]] {
        // 从 UserDefaults 读取并尝试转换为字典类型，失败则返回空字典
        return defaults.object(forKey: storageKey) as? [String: [CGFloat]] ?? [:]
    }
}
