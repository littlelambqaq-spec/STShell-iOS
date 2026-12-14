import Foundation
import WebKit

final class AdBlockManager {
    static let shared = AdBlockManager()
    private let ruleIdentifier = "com.baibaoge.adblock.rules.v1"

    private let rulesJSON = #"""
[
    {
        "trigger": {
            "url-filter": ".*(doubleclick\\.net|googlesyndication\\.com|googleadservices\\.com|adservice\\.google\\.|pagead2\\.googlesyndication|adnxs\\.com|taboola\\.com|outbrain\\.com|criteo\\.com|pubmatic\\.com|rubiconproject\\.com|popads\\.net|popcash\\.net|propellerads\\.com|mgid\\.com|revcontent\\.com|pos\\.baidu\\.com|cpro\\.baidu\\.com|eclick\\.baidu\\.com).*"
        },
        "action": {
            "type": "block"
        }
    },
    {
        "trigger": {
            "url-filter": ".*",
            "resource-type": [
                "popup"
            ]
        },
        "action": {
            "type": "block"
        }
    }
]
"""#

    func apply(to userContentController: WKUserContentController, enabled: Bool) {
        userContentController.removeAllContentRuleLists()
        guard enabled else { return }

        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: ruleIdentifier,
            encodedContentRuleList: rulesJSON
        ) { ruleList, error in
            if let ruleList = ruleList {
                DispatchQueue.main.async {
                    userContentController.add(ruleList)
                }
            } else if let error = error {
                print("[AdBlock] Compile error: \(error)")
            }
        }
    }
}
