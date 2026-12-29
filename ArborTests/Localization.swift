import Foundation

/// 从 App 自己的本地化表取串（单元测试托管在「我的电脑.app」里，`Bundle.main` 就是它）。
///
/// 断言里不要写死英文：中文系统会返回本地化文案，英文 CI 返回英文，两边都对得上。
/// 带插值的串（"%@ - Copy"、"500 bytes"）不要用这个取，直接断言结构（见各测试里的注释）。
func L(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: nil, table: nil)
}
