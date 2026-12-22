"""Check the live legal links actually shown by the paywall.

Network availability is not an application regression; destinations are verified
against the production source declarations and Link consumers instead.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]

class OfficialWebsiteLinkTests(unittest.TestCase):
    def test_paywall_links_use_current_official_pages(self):
        source = (ROOT / 'Modules/Features/Subscription/PaywallView.swift').read_text()
        privacy = re.search(r'private let privacyPolicyURL = URL\(string: "([^"]+)"\)', source)
        terms = re.search(r'private let paidTermsURL = URL\(string: "([^"]+)"\)', source)
        self.assertIsNotNone(privacy, 'Paywall privacy destination must be declared')
        self.assertIsNotNone(terms, 'Paywall EULA destination must be declared')
        self.assertEqual(privacy.group(1), 'https://yuedureader.com/privacy')
        self.assertEqual(terms.group(1), 'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/')
        self.assertIn('Link(localized("使用條款 (EULA)"), destination: paidTermsURL)', source)
        self.assertIn('Link(localized("隱私政策"), destination: privacyPolicyURL)', source)

    def test_about_page_does_not_render_product_brand_as_its_title(self):
        profile = (ROOT / 'Modules/Features/Settings/ProfileView.swift').read_text()
        about = profile[profile.index('struct AboutSupportView'):]
        self.assertIn('.navigationTitle("关于")', about)
        self.assertNotIn('PersonalBuildFeatures.appDisplayName', about)
        self.assertNotIn('About Yingxia', about)
        row = profile[profile.index('NavigationLink {\n                            AboutSupportView'):profile.index('private var profileSections') if 'private var profileSections' in profile else profile.index('struct AboutSupportView')]
        self.assertIn('Label("关于", systemImage:', row)

    def test_eula_is_not_declared_as_a_settings_profile_link(self):
        settings = (ROOT / 'Modules/Features/Settings/ProfileView.swift').read_text()
        self.assertNotIn('paidTermsURL', settings)

if __name__ == '__main__':
    unittest.main(verbosity=2)
