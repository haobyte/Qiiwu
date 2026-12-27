import Foundation

let auto = InterfaceLanguage.system
for locale in ["zh", "zh-Hans-CN", "zh-Hant-HK", "zh_TW", "yue-HK", "cmn"] {
    precondition(auto.resolved(preferences: [locale, "en-US"]) == .chinese)
}
for locale in ["en", "en-GB", "en_US"] {
    precondition(auto.resolved(preferences: [locale, "zh-CN"]) == .english)
}
precondition(auto.resolved(preferences:["fr-FR","zh-CN","en"]) == .chinese)
precondition(auto.resolved(preferences:["ko-KR","ja"]) == .english)
precondition(auto.resolved(preferences:[]) == .english)
precondition(InterfaceLanguage.english.resolved(preferences:["zh-Hans"]) == .english)
precondition(InterfaceLanguage.chinese.resolved(preferences:["en-US"]) == .chinese)
let suite = "test.language." + UUID().uuidString
let defaults = UserDefaults(suiteName:suite)!
defer {defaults.removePersistentDomain(forName:suite)}
precondition(InterfaceLanguage(defaults:defaults) == .system)
for lang in [InterfaceLanguage.english,.chinese,.system] {
    lang.save(to:defaults)
    precondition(InterfaceLanguage(defaults:defaults)==lang)
}
precondition(defaults.object(forKey:InterfaceLanguage.preferenceKey) == nil)
precondition(Phrase.size(24).en.contains("24 MB"))
print("Language selection, fallback and preference tests passed")
