import Foundation

/// Conservatively uses a person's place of birth, not language or nationality inference.
enum TMDBDomesticPeoplePolicy {
    static func filter(_ people: [TMDBCatalog.Person], birthplaces: [Int: String]) -> [TMDBCatalog.Person] {
        people.filter { isMainlandChinaBirthplace(birthplaces[$0.id]) }
    }

    static func isMainlandChinaBirthplace(_ birthplace: String?) -> Bool {
        guard let raw = birthplace else { return false }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !value.isEmpty else { return false }
        let tokens = Set(value.split(whereSeparator: { !($0.isASCII && ($0.isLetter || $0.isNumber)) }).map(String.init))
        let outsideMainland = ["hong kong", "hongkong", "xianggang", "香港", "macau", "macao", "澳門", "澳门",
                               "taiwan", "台湾", "臺灣", "taipei", "台北", "臺北", "kaohsiung", "高雄"]
        guard !outsideMainland.contains(where: { value.contains($0) }) else { return false }
        let nonMainlandCountries: Set<String> = [
            "usa", "canada", "mexico", "brazil", "argentina", "united", "kingdom", "england", "scotland", "wales", "ireland",
            "france", "germany", "italy", "spain", "portugal", "netherlands", "belgium", "switzerland", "austria", "sweden",
            "norway", "denmark", "finland", "poland", "russia", "ukraine", "turkey", "japan", "korea", "singapore",
            "malaysia", "indonesia", "thailand", "vietnam", "india", "pakistan", "bangladesh", "srilanka", "australia",
            "zealand", "mongolia", "nepal", "iran", "iraq", "israel", "egypt", "southafrica", "nigeria", "kenya"
        ]
        guard tokens.isDisjoint(with: nonMainlandCountries) else { return false }
        let hanEvidence = [
            "中国", "中國", "中华人民共和国", "中華人民共和國", "北京", "上海", "天津", "重庆", "重慶", "河北", "山西",
            "辽宁", "遼寧", "吉林", "黑龙江", "黑龍江", "江苏", "江蘇", "浙江", "安徽", "福建", "江西", "山东", "山東",
            "河南", "湖北", "湖南", "广东", "廣東", "海南", "四川", "贵州", "貴州", "云南", "雲南", "陕西", "陝西",
            "甘肃", "甘肅", "青海", "内蒙古", "內蒙古", "广西", "廣西", "西藏", "宁夏", "寧夏", "新疆"
        ]
        if hanEvidence.contains(where: { value.contains($0) }) { return true }
        let mainlandTokens: Set<String> = [
            "china", "prc", "beijing", "peking", "shanghai", "tianjin", "chongqing", "hebei", "shanxi",
            "liaoning", "jilin", "heilongjiang", "jiangsu", "zhejiang", "anhui", "fujian", "jiangxi", "shandong",
            "henan", "hubei", "hunan", "guangdong", "hainan", "sichuan", "guizhou", "yunnan", "shaanxi", "gansu",
            "qinghai", "neimenggu", "guangxi", "tibet", "xizang", "ningxia", "xinjiang"
        ]
        return !tokens.isDisjoint(with: mainlandTokens)
    }
}
