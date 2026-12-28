import XCTest
import SwiftUI
import UIKit
import UserNotifications
@testable import OshiReader

final class I18nTranslationsTests: XCTestCase {

    private var db: LocalDB!

    override func setUpWithError() throws {
        try super.setUpWithError()
        db = LocalDB.shared
        db.terms.removeAll()
        db.feedItems.removeAll()
        db.savedPages.removeAll()
        db.customUrls.removeAll()
        db.amebloBlogs.removeAll()
        db.hiddenItems.removeAll()
        db.compositions.removeAll()
        db.setSubscribedPlatforms(platforms: ["news", "tver", "youtube", "yahoonews", "custom"])
    }

    override func tearDownWithError() throws {
        db = nil
        try super.tearDownWithError()
    }

    func testHintsNameTheScheduleTab() {
        let i18n = I18nManager.shared
        let previous = i18n.lang
        defer { i18n.setLanguage(previous) }
        for language in ["en", "ja", "zh-TW", "zh-CN"] {
            i18n.setLanguage(language)
            for key in ["oshiEventsFooter", "oshiTicketFooterBellOff"] {
                XCTAssertTrue(i18n.t(key).contains(i18n.t("tabSchedule")), "\(key) \(language)")
                XCTAssertFalse(i18n.t(key).contains(i18n.t("tabFeed")), "\(key) \(language)")
            }
        }
    }

    func testTranslations() throws {
        let i18n = I18nManager.shared
        
        i18n.setLanguage("ja")
        XCTAssertEqual(i18n.lang, "ja")
        XCTAssertEqual(i18n.t("appTitle"), "推しリーダー")
        XCTAssertEqual(i18n.t("tabFeed"), "フィード")
        XCTAssertEqual(i18n.t("tabSaved"), "ブックマーク")
        XCTAssertEqual(i18n.t("sourceSelectionMenu"), "ソース選択")
        XCTAssertEqual(i18n.t("searchSavedUrls"), "保存済みURL")
        XCTAssertEqual(i18n.t("searchEmptyKeywordBody"), "キーワードを入力するか、上の保存済みキーワードを選択してください。")
        XCTAssertEqual(i18n.t("selectMultipleImages"), "複数の画像を選択")
        XCTAssertTrue(i18n.t("privacySentBody").contains("Googleサービス"))
        XCTAssertFalse(i18n.t("privacySentBody").contains("ホスト機能"))
        
        i18n.setLanguage("en")
        XCTAssertEqual(i18n.lang, "en")
        XCTAssertEqual(i18n.t("appTitle"), "oshireader")
        XCTAssertEqual(i18n.t("tabFeed"), "Feed")
        XCTAssertEqual(i18n.t("tabSaved"), "Saved")
        XCTAssertEqual(i18n.t("sourceSelectionMenu"), "Source Selection")
        XCTAssertEqual(i18n.t("searchSavedUrls"), "Saved URLs")
        XCTAssertEqual(i18n.t("searchAddKeywordHint"), "Add watch keywords in Settings, or type a keyword here.")
        XCTAssertEqual(i18n.t("imageNoLargeImages"), "No large images found on this page.")
        XCTAssertTrue(i18n.t("privacySentBody").contains("Google services"))
        XCTAssertFalse(i18n.t("privacySentBody").contains("hosted"))
        
        i18n.setLanguage("zh-TW")
        XCTAssertEqual(i18n.lang, "zh-TW")
        XCTAssertEqual(i18n.t("appTitle"), "oshireader")
        XCTAssertEqual(i18n.t("tabFeed"), "動態")
        XCTAssertEqual(i18n.t("tabSaved"), "已儲存")
        XCTAssertEqual(i18n.t("sourceSelectionMenu"), "來源選擇")
        
        i18n.setLanguage("zh-CN")
        XCTAssertEqual(i18n.lang, "zh-CN")
        XCTAssertEqual(i18n.t("appTitle"), "oshireader")
        XCTAssertEqual(i18n.t("tabFeed"), "动态")
        XCTAssertEqual(i18n.t("tabSaved"), "已保存")
        XCTAssertEqual(i18n.t("sourceSelectionMenu"), "来源选择")
    }

    func testDeviceDefaultLanguageMapsPreferredLanguages() {
        XCTAssertEqual(SharedAppLanguage.deviceDefault(preferredLanguages: ["zh-Hant-TW"]), "zh-TW")
        XCTAssertEqual(SharedAppLanguage.deviceDefault(preferredLanguages: ["zh-Hant-HK"]), "zh-TW")
        XCTAssertEqual(SharedAppLanguage.deviceDefault(preferredLanguages: ["zh-HK"]), "zh-TW")
        XCTAssertEqual(SharedAppLanguage.deviceDefault(preferredLanguages: ["zh-Hans-CN"]), "zh-CN")
        XCTAssertEqual(SharedAppLanguage.deviceDefault(preferredLanguages: ["zh-Hans-SG"]), "zh-CN")
        XCTAssertEqual(SharedAppLanguage.deviceDefault(preferredLanguages: ["en-GB"]), "en")
        XCTAssertEqual(SharedAppLanguage.deviceDefault(preferredLanguages: ["ja-JP"]), "ja")
        XCTAssertEqual(SharedAppLanguage.deviceDefault(preferredLanguages: ["ko-KR", "zh-Hant-TW"]), "zh-TW")
        XCTAssertEqual(SharedAppLanguage.deviceDefault(preferredLanguages: ["ko-KR"]), "ja")
        XCTAssertEqual(SharedAppLanguage.deviceDefault(preferredLanguages: []), "ja")
    }

    func testLanguageSeedUsesDeviceLanguageOnlyOnFreshInstall() throws {
        let suiteName = "lang-seed-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let active = UUID()
        let key = LocalProfileStore.defaultsKey("selected_lang", profileID: active)

        LocalProfileStore.seedLanguageIfNeeded(
            profileIDs: [active], activeProfileID: active, isFreshInstall: true,
            defaults: defaults, preferredLanguages: ["zh-Hans-CN"]
        )
        XCTAssertEqual(defaults.string(forKey: key), "zh-CN")

        // Runs once: a later launch never overrides it.
        defaults.removeObject(forKey: key)
        LocalProfileStore.seedLanguageIfNeeded(
            profileIDs: [active], activeProfileID: active, isFreshInstall: true,
            defaults: defaults, preferredLanguages: ["en-US"]
        )
        XCTAssertNil(defaults.string(forKey: key))
    }

    func testLanguageSeedKeepsJapaneseForExistingInstall() throws {
        let suiteName = "lang-seed-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let unset = UUID(), chosen = UUID()
        defaults.set("en", forKey: LocalProfileStore.defaultsKey("selected_lang", profileID: chosen))

        LocalProfileStore.seedLanguageIfNeeded(
            profileIDs: [unset, chosen], activeProfileID: unset, isFreshInstall: false,
            defaults: defaults, preferredLanguages: ["zh-Hant-TW"]
        )
        XCTAssertEqual(defaults.string(forKey: LocalProfileStore.defaultsKey("selected_lang", profileID: unset)), "ja")
        XCTAssertEqual(defaults.string(forKey: LocalProfileStore.defaultsKey("selected_lang", profileID: chosen)), "en")
    }
}
