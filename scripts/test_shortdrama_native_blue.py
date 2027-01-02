#!/usr/bin/env python3
"""Short-drama System Blue source contracts, not UIKit rendering tests."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
VIEWS = ROOT / 'Packages/IDJNativeUI/Sources/IDJNativeUI/Upstream/STV/Views'
THEME = (VIEWS / 'Theme.swift').read_text()
YM = (VIEWS / 'YimengPrimitives.swift').read_text()
HOME = (VIEWS / 'HomeComponents.swift').read_text()
DETAIL = (VIEWS / 'DramaDetailView.swift').read_text()
FIELD = (VIEWS / 'ChannelPanelSearchField.swift').read_text()

class ShortDramaNativeBlueContracts(unittest.TestCase):
    def test_accent_uses_semantic_system_blue_not_fixed_rgb(self):
        self.assertIn('static let accent = Color(uiColor: .systemBlue)', THEME)
        self.assertNotRegex(THEME, r'static let accent = adaptive')

    def test_blue_variants_resolve_host_traits(self):
        self.assertIn('UIColor.systemBlue.resolvedColor(with: traits)', THEME)
        self.assertIn('.withAlphaComponent(traits.userInterfaceStyle == .dark ? dark : light)', THEME)

    def test_soft_and_line_keep_appearance_specific_alpha(self):
        self.assertIn('static let accentSoft = blue(light: 0.11, dark: 0.15)', THEME)
        self.assertIn('static let accentLine = blue(light: 0.36, dark: 0.44)', THEME)

    def test_both_ambient_variants_are_blue(self):
        for name in ('ambientWarm', 'ambientCool'):
            line = next(x for x in THEME.splitlines() if f'static let {name} =' in x)
            self.assertEqual(line.count('blue('), 2)

    def test_foreground_is_white_and_light_progress_is_not_blue_on_blue(self):
        self.assertIn('static let onAccent = Color.white', THEME)
        self.assertIn('let progFill: Color = useAccentFill ? STVTheme.onAccent : STVTheme.accent', DETAIL)

    def test_doodle_controls_share_blue(self):
        self.assertIn('static let blue = STVTheme.accent', YM)
        self.assertIn('static func accent(_ _: ColorScheme) -> Color { blue }', YM)
        self.assertNotIn('static let lime', YM)

    def test_home_direct_brand_consumers_are_blue(self):
        self.assertEqual(HOME.count('YMTheme.blue'), 7)
        self.assertNotIn('YMTheme.lime', HOME + DETAIL)

    def test_native_search_focus_and_caret_are_blue(self):
        self.assertIn('field.tintColor = .systemBlue', FIELD)
        self.assertIn('UIColor.systemBlue.withAlphaComponent(0.55)', FIELD)
        self.assertNotIn('systemGreen', FIELD)

    def test_old_brand_rgb_is_absent_from_theme_and_doodle_tokens(self):
        for old in ('0.784, green: 0.961, blue: 0.259', '0.310, green: 0.420, blue: 0.000',
                    '79, 107, 0', '200, 245, 66', '160, 210, 80', '70, 100, 50'):
            self.assertNotIn(old, THEME + YM)
        for file in VIEWS.glob('*.swift'):
            self.assertNotIn('YMTheme.lime', file.read_text(), str(file))

    def test_semantic_status_favorite_and_rank_colors_are_preserved(self):
        for marker in ('static let ok = rgba(light: (30, 158, 87, 1)',
                       'static let okSoft = rgba(light: (30, 158, 87, 0.12)',
                       'static let favorite = rgba(light: (230, 57, 132, 1)',
                       'static let gold = rgba(light: (219, 154, 0, 1)'):
            self.assertIn(marker, THEME)
        music = ROOT / 'Packages/CodaMusic/Sources/Coda/DesignSystem/Theme.swift'
        self.assertNotIn('STVTheme', music.read_text())

if __name__ == '__main__':
    unittest.main(verbosity=2)
