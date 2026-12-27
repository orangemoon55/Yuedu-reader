#!/usr/bin/env python3
"""Local, dependency-free SOURCE checks. These do not compile or execute SwiftUI."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
UI = ROOT / "Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream"
VIEW = (UI / "DiscoveryView.swift").read_text()
PRESENTATION = (UI / "LocalFilmSearchPresentation.swift").read_text()
RESULTS = (UI / "LocalFilmSearchResults.swift").read_text()
DESTINATION = (UI / "LocalFilmGroupDestination.swift").read_text()
DETAIL = (UI / "SitesView.swift").read_text()
RESOURCES = (UI / "LocalFilmResourcesView.swift").read_text()
DETAIL_PAGE = (UI / "DiscoverDetailView.swift").read_text()
LOCAL_POSTER_RESOURCES = (UI / "LocalFilmPosterResources.swift").read_text()
CLOUD_ROUTE_POLICY = (ROOT / "Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/CloudDriveRoutePolicy.swift").read_text()
AGGREGATION = (ROOT / "Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/FilmSearchAggregation.swift").read_text()


def between(source, first, last):
    return source.split(first, 1)[1].split(last, 1)[0]


class FilmSearchUISourceTests(unittest.TestCase):
    def test_phone_default_is_list_without_left_rail(self):
        ios = between(VIEW, '/// Phone and tablet search', '#elseif !os(tvOS)')
        self.assertIn('private var showsList = true', ios)
        self.assertIn('@AppStorage("searchResultsAsList59")', ios)
        self.assertNotIn('SearchSiteRail', VIEW)
        self.assertNotIn('railWidth', VIEW)
        self.assertIn('search.sources.strip', VIEW)
        columns = between(VIEW, 'private func resultColumns', '/// Empty results')
        self.assertIn('if listed { return [GridItem(.flexible(minimum: 0)', columns)

    def test_three_native_local_filter_menus(self):
        menus = between(VIEW, 'private var localResultFilters', 'private var searchGroupTabs')
        for title, key in [('类型', 'type'), ('分类', 'category'), ('年份', 'year')]:
            self.assertIn(f'localResultFilterMenu("{title}"', menus)
            self.assertIn(f'id: "{key}"', menus)
        self.assertIn('Menu {', menus)
        self.assertIn('Picker(title, selection: selection)', menus)
        self.assertIn('Text("不限").tag("")', menus)
        self.assertIn('仅筛选已返回结果，不会因筛选额外请求站点。', menus)
        self.assertIn('search.filter.reset', menus)
        self.assertNotRegex(menus, r'model\.(search|loadMore|resume)\(')

    def test_aggregation_is_built_off_main_and_consumed_not_reimplemented_in_body(self):
        self.assertIn('FilmSearchAggregation.groups(items)', PRESENTATION)
        task = between(VIEW, '.task(id: localResultRevision)', '.appOnChange(of: model.keyword)')
        self.assertIn('let items = model.items', task)
        links = between(VIEW, '@ViewBuilder private func resultLinks', 'private var listed')
        ios, desktop = links.split('#else', 1)
        self.assertIn('ForEach(localResults.cards)', ios)
        self.assertIn('LocalFilmSearchResultLink', ios)
        self.assertIn('ForEach(posters)', desktop)
        self.assertIn('CatalogDestination(video: item.video', desktop)

    def test_escaping_destination_only_captures_frozen_values(self):
        body = between(RESULTS, 'var body: some View {', '/// Only immutable')
        for field in ['group = card.group', 'origin = origin', 'jarURL = jarURL']:
            self.assertIn('let ' + field, body)
        destination = between(body, 'RouteLink {', '} label:')
        self.assertIn('LocalFilmGroupDestination(card: card, origin: origin, jarURL: jarURL)', destination)
        self.assertNotRegex(destination, r'\b(self|store|model|config)\b')

    def test_history_is_only_saved_on_submit_not_detail_appear(self):
        self.assertNotIn('.onAppear { rememberQuery()', VIEW)
        self.assertIn('rememberQuery(keyword)', VIEW)

    def test_filtering_runs_off_main_and_cancels_with_view(self):
        task = between(VIEW, '.task(id: localResultRevision)', '.appOnChange(of: model.keyword)')
        self.assertIn('Task.detached(priority: .userInitiated)', task)
        self.assertIn('LocalFilmSearchPresentation.build(items: items, filters: filters)', task)
        self.assertIn('publicationRevision: model.publicationRevision', VIEW)
        self.assertIn('withTaskCancellationHandler', task)
        self.assertIn('onCancel: { work.cancel() }', task)
        self.assertIn('guard !Task.isCancelled', task)
        self.assertIn('main=\\(Thread.isMainThread) items=\\(items.count)', PRESENTATION)

    def test_facet_filters_match_the_same_original_resource(self):
        self.assertIn('facets.contains(where: { $0.matches(filters) })', PRESENTATION)
        matches = between(PRESENTATION, 'func matches(_ filters:', 'private static func tags')
        self.assertIn('type == filters.type', matches)
        self.assertIn('&& (filters.category.isEmpty || categories.contains(filters.category))', matches)
        self.assertIn('&& (filters.year.isEmpty || year == filters.year)', matches)
        self.assertIn('facets.first(where: { $0.matches(filters) })', PRESENTATION)

    def test_same_title_groups_keep_every_source_without_snapshot_preselection(self):
        for token in ('public static func titleKey(_ video: Video) -> String?',
                      'guard video.action == nil, !video.isFolder else { return nil }',
                      'video.name.precomposedStringWithCanonicalMapping', 'resources: resources'):
            self.assertIn(token, AGGREGATION)
        options = between(DESTINATION, 'private var sourceOptions:', 'private var selectedSource:')
        for token in ('group.resources.map', 'id: resource.id, video: resource.video, site: resource.site',
                      'origin: origin, jarURL: jarURL'):
            self.assertIn(token, options)
        self.assertIn('CatalogClient(site: site, origin: origin, jarURL: jarURL)', DESTINATION)
        route = between(DESTINATION, 'var body: some View {', '.accessibilityIdentifier("search.titleGroup.')
        for token in ('VideoDetailView(', 'video: selectedSource.video', 'client: selectedSource.client',
                      'autoPlayOnOpen: false', 'sourceOptions: sourceOptions',
                      'selectedSourceID: selectedSource.id', 'onSelectSource: { id in selectedResourceID = id }',
                      '.id("\\(group.id)#\\(selectedSource.id)")'):
            self.assertIn(token, route)
        self.assertNotIn('sourceSites', route)
        self.assertNotIn('onSelectSite', route)
        self.assertNotIn('RouteLink {', route)
        self.assertNotIn('autoPlayOnOpen: true', route)
        # Search quality/line/file guesses may be displayed, never used to choose playback.
        self.assertNotRegex(DESTINATION, r'preferred(?:Quality|Flag|Episode)|card\.choices|FilmResourceQuality\.best\(')

    def test_search_quality_is_optional_site_annotation_not_site_name_inference(self):
        self.assertNotIn('private func qualitySort(', DESTINATION)
        self.assertIn('FilmResourceQuality.best(for: resource.video)', PRESENTATION)
        self.assertIn('if rank > 0, seenQuality.insert(quality).inserted', PRESENTATION)
        self.assertIn('let quality = qualities.isEmpty ? "" : "站点标注："', PRESENTATION)
        self.assertNotIn('画质待确认', PRESENTATION + RESULTS)
        # Both row and grid must omit the label when no quality metadata exists.
        self.assertEqual(RESULTS.count('if !card.qualitySummary.isEmpty {'), 2)
        self.assertEqual(RESULTS.count('Text(card.qualitySummary)'), 2)
        quality_rules = AGGREGATION.split('public enum FilmResourceQuality {', 1)[1]
        self.assertIn('bounded(video.remarks) + " " + bounded(video.name)', quality_rules)
        self.assertNotRegex(quality_rules + PRESENTATION, r'(?:resource\.)?site\.name|SourceLabel\(')

    def test_shared_detail_surface_mounts_resources_before_detail_loading_branch(self):
        catalog = between(DETAIL, 'struct CatalogDestination: View {', '/// A plugin setting')
        for token in ('LocalFilmSourceOption(', 'sourceOptions: [option]', 'VideoDetailView(video: video'):
            self.assertIn(token, catalog)
        mobile = between(DETAIL, 'private var mobileDetailPage:', 'private var mobileDetailHeader:')
        # Picker is a sibling BEFORE the success/error/skeleton branch, so a failed
        # or still-loading site never traps the user on that source.
        self.assertRegex(mobile, r'header\s+if detail != nil\s*\{\s*episodePanel\s*\}\s+localSourcePicker\s+if detail != nil\s*\{\s*tmdbExtras')
        self.assertIn('else if let error { errorCard(error)', mobile)
        self.assertIn('else { DetailSkeleton() }', mobile)
        self.assertNotRegex(mobile, r'\.disabled\((?:busy|detail == nil)\)')
        picker = between(DETAIL, 'private var localSourcePicker:', 'private var mobileDetailTools:')
        for token in ('LocalFilmResourcesView(options: sourceOptions',
                      'selectedID: selectedSourceID', 'selectResource: select'):
            self.assertIn(token, picker)
        self.assertNotIn('selectSite', picker)
        self.assertNotRegex(picker, r'\bbusy\b|if let detail|\.disabled\(')

    def test_source_pills_without_quality_groups_keep_actual_episodes(self):
        self.assertNotIn('LocalFilmSiteOption', DESTINATION)
        self.assertNotIn('sourceSites', DETAIL)
        self.assertNotIn('selectSite', RESOURCES)
        for obsolete in ('ForEach(index.available)', 'index.sourceCount(', 'index.count(', 'detail.resourceQuality'):
            self.assertNotIn(obsolete, RESOURCES)
        for token in ('ForEach(visibleOptions)', 'seen.insert($0.id).inserted',
                      'Text(option.label)', 'Text(option.resourceTitle)',
                      'selectResource(option.id)', 'detail.source.', 'detail.sources',
                      'detail.source.mediaInfo'):
            self.assertIn(token, RESOURCES)
        self.assertNotRegex(RESOURCES, r'qualityGroup|decoderChoices|preferredEpisode|preferredFlag|\.play\(')
        panel = between(DETAIL, '@ViewBuilder private var episodePanel:', '#if os(iOS)\n    private func mobileEpisodePanel')
        self.assertIn('if let detail', panel)
        self.assertIn('detail.episodes.isEmpty', panel)
        self.assertIn('let items = activeEpisodes', panel)
        self.assertIn('mobileEpisodePanel(items)', panel)
        active = between(DETAIL, 'private var activeEpisodes:', 'private var ')
        self.assertIn('(detail?.episodes ?? []).filter { $0.flag == flag }', active)

    def test_header_does_not_mount_obsolete_tools_strip(self):
        header = between(DETAIL, 'private var mobileDetailHeader:', 'private var localSourcePicker:')
        self.assertIn('mobileDetailHeader', between(DETAIL, 'private var header:', 'private var mobileDetailPage:'))
        for token in ('LocalCatalogDetailTitle(', 'LocalCatalogMetadataPills(', 'playControl', 'playbackBanner'):
            self.assertIn(token, header)
        for obsolete in ('mobileDetailTools', 'LocalCatalogArtworkControls', 'detail.match', '.overlay'):
            self.assertNotIn(obsolete, header)
        # The old declaration may remain unused; only references outside its body
        # could mount it. Do not treat that declaration as a visible overlay.
        without_tools = re.sub(r'private var mobileDetailTools: some View.*?(?=private var mobileTMDBStatus:)', '', DETAIL, flags=re.S)
        self.assertNotIn('mobileDetailTools', without_tools)

    def test_result_revision_still_tracks_model_publications(self):
        model = (ROOT / 'Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/SearchModel.swift').read_text()
        self.assertIn('publicationRevision &+= 1; invalidateResults()', model)
        self.assertIn('publicationRevision == other.publicationRevision', PRESENTATION)
        self.assertIn('publicationRevision: model.publicationRevision', VIEW)

    def test_detail_loading_caches_bounded_text_and_retries_auto_play(self):
        detail = (UI / "SitesView.swift").read_text()
        self.assertIn("Task.detached(priority: .utility) { LocalCatalogDetailPresentation(video: value) }", detail)
        self.assertIn("private func loadDetailAndAutoPlay() async", detail)
        self.assertIn("private func autoPlayIfRequested() async", detail)
        self.assertIn("guard autoPlayOnOpen, !hasAutoPlayed, !busy, detail != nil", detail)
        self.assertIn("retry: detail == nil && !embeddedResourcesOnly ? { startRequest { await loadDetailAndAutoPlay() } } : nil", detail)

    def test_empty_filtered_results_still_leave_pagination_footer_visible(self):
        content = between(VIEW, '@ViewBuilder private func searchResultContent', 'private func resultColumns')
        self.assertIn('} else if posters.isEmpty {', content)
        self.assertIn('} else if localResults.cards.isEmpty {', content)
        filtered = content.index('} else if localResults.cards.isEmpty {')
        footer = content.index('// This footer intentionally depends on raw results')
        self.assertGreater(footer, filtered)
        self.assertIn('#endif', content[filtered:footer])
        self.assertIn('model.visiblePageErrors', content[footer:])
        self.assertIn('model.canLoadMore(model.selectedSource, excludingFailed: true)', content[footer:])
        self.assertIn('requestNextPage(config: config)', content[footer:])
        self.assertNotIn('localResults.cards', content[footer:])

    def test_card_has_real_metadata_and_no_fabricated_rating(self):
        for field in ['card.title', 'card.detail', 'card.synopsis', 'card.sourceSummary', 'card.qualitySummary']:
            self.assertIn(field, RESULTS)
        self.assertIn('HStack(alignment: .top', RESULTS)
        self.assertNotRegex(RESULTS, r'Text\([^\n]*(?:7\.1|8\.5|9\.0)|Image\(systemName: "star')
        self.assertNotRegex(PRESENTATION, r'let (?:score|rating)\s*=')
        self.assertIn("FilmResourceQuality.best(for: resource.video)", PRESENTATION)
        self.assertIn('sourceIDs.insert(resource.site.id)', PRESENTATION)
        self.assertIn('let group: SearchVideoGroup', PRESENTATION)

    def test_bounded_display_text_and_stable_identity(self):
        self.assertIn('value.utf16.prefix(limit + 1)', PRESENTATION)
        self.assertIn('(0xD800...0xDBFF).contains(last)', PRESENTATION)
        self.assertIn('var id: String { group.id }', PRESENTATION)
        self.assertNotIn('UUID()', PRESENTATION + RESULTS)
        self.assertIn('dynamicTypeSize.isAccessibilitySize', RESULTS)

    def test_source_group_pause_and_retry_controls_are_preserved(self):
        for token in ['search.groups', 'model.selectGroup(group.id)', 'model.select(id.isEmpty ? nil : id)',
                      'model.stop()', 'model.resume(config: config)', 'Button("重试下一页")']:
            self.assertIn(token, VIEW)


    def test_detail_routes_hide_authenticated_drives_but_keep_source_login_routes(self):
        self.assertIn('allowSourceSignIn: client.site.isCatPawOpen', DETAIL)
        self.assertIn('CloudDriveRoutePolicy.isAvailable(flag: $0, accounts: accounts,', DETAIL)
        self.assertIn('NotificationCenter.default.publisher(for: CloudFiles.drivesChanged)', DETAIL)
        self.assertIn('_ = cloudDriveRevision', DETAIL)
        for drive in ('baiduCookie', 'pan115Cookie', 'ucToken', 'xunlei', 'wexPreferences'):
            self.assertIn(drive, CLOUD_ROUTE_POLICY)
        self.assertIn('allowSourceSignIn: Bool = false', CLOUD_ROUTE_POLICY)
        self.assertIn('if allowSourceSignIn { return true }', CLOUD_ROUTE_POLICY)
        self.assertIn('"嘟嘟"', CLOUD_ROUTE_POLICY)
        self.assertIn('// Other source-defined routes may be genuinely public; leave those available.', CLOUD_ROUTE_POLICY)

    @unittest.skipUnless(shutil.which('swiftc'), 'swiftc unavailable; production drive route policy not compiled')
    def test_cloud_drive_route_policy_executable(self):
        account = '''
struct XunleiAccount { var deviceId = ""; var deviceSign = ""; var peerId = "" }
public struct CloudDriveAccounts {
    var quarkCookie = ""; var quarkServiceTicket: String? = nil
    var ucCookie = ""; var ucToken = ""; var token = ""
    var baiduCookie: String? = nil; var pan115Cookie: String? = nil
    var xunlei: XunleiAccount? = nil; var wexPreferences: [String: String]? = nil
}
'''
        fixture = '''
@main struct Fixture {
 static func main() {
  let empty = CloudDriveAccounts()
  precondition(!CloudDriveRoutePolicy.isAvailable(flag: "百度网盘", accounts: empty))
  precondition(!CloudDriveRoutePolicy.isAvailable(flag: "115", accounts: empty))
  precondition(!CloudDriveRoutePolicy.isAvailable(flag: "夸克", accounts: empty))
  precondition(!CloudDriveRoutePolicy.isAvailable(flag: "UC网盘", accounts: empty))
  precondition(!CloudDriveRoutePolicy.isAvailable(flag: "迅雷", accounts: empty))
  precondition(!CloudDriveRoutePolicy.isAvailable(flag: "Wex盘", accounts: empty))
  precondition(!CloudDriveRoutePolicy.isAvailable(flag: "嘟嘟网盘", accounts: empty))
  precondition(CloudDriveRoutePolicy.isAvailable(flag: "夸克网盘", accounts: empty, allowSourceSignIn: true))
  var baidu = empty; baidu.baiduCookie = " BDUSS=x "
  precondition(CloudDriveRoutePolicy.isAvailable(flag: "百度", accounts: baidu))
  precondition(CloudDriveRoutePolicy.isAvailable(flag: "嘟嘟", accounts: baidu))
  var pan115 = empty; pan115.pan115Cookie = " cookie "
  precondition(CloudDriveRoutePolicy.isAvailable(flag: "115", accounts: pan115))
  var quark = empty; quark.quarkCookie = "cookie"
  precondition(CloudDriveRoutePolicy.isAvailable(flag: "夸克", accounts: quark))
  var uc = empty; uc.ucToken = "token"
  precondition(CloudDriveRoutePolicy.isAvailable(flag: "UC 极速", accounts: uc))
  precondition(CloudDriveRoutePolicy.isAvailable(flag: "公开站点", accounts: empty))
  print("PASS: drive route auth policy")
 }
}
'''
        with tempfile.TemporaryDirectory(prefix='readcc-drive-policy-') as directory:
            root = Path(directory)
            source = root / 'Fixture.swift'
            source.write_text(account + CLOUD_ROUTE_POLICY + fixture)
            binary = root / 'fixture'
            subprocess.run(['swiftc', '-parse-as-library', str(source), '-o', str(binary)], check=True, timeout=90)
            run = subprocess.run([str(binary)], capture_output=True, text=True, check=True, timeout=10)
            self.assertIn('PASS: drive route auth policy', run.stdout)

    def test_empty_poster_resources_direct_to_real_pan_search_not_global_search(self):
        self.assertIn('当前站点未找到同名片源，可重试，或使用下方盘搜查找网盘资源。', LOCAL_POSTER_RESOURCES)
        self.assertNotIn('全局搜源', LOCAL_POSTER_RESOURCES)

        identity = between(DETAIL_PAGE, 'private func mobileIdentity(', 'private var currentPlayable:')
        self.assertIn('detailMenu', identity)
        ios_identity = between(DETAIL_PAGE, 'private var detailMenu:', '#endif')
        self.assertIn('discover.panSearch', ios_identity)
        self.assertIn('discover.panSettings', ios_identity)
        self.assertNotIn('discover.findSources', ios_identity)
        self.assertIn('ShareLink(', ios_identity)
        self.assertIn('panShown.toggle()', ios_identity)
        self.assertIn('panSettingsShown = true', ios_identity)
        pan = (UI / "PanSearchView.swift").read_text()
        self.assertIn('return try await PanSearchService.search(query, year: year)', pan)
        self.assertIn('PanSearchService.check(items, refresh: refresh, manual: refresh)', pan)
        self.assertIn('components(separatedBy: CharacterSet(charactersIn:', LOCAL_POSTER_RESOURCES)
        self.assertIn('(category ?? "").unicodeScalars.prefix(512)', LOCAL_POSTER_RESOURCES)
        self.assertIn('conflictsWithMediaType(item.video.category, movie: movie)', LOCAL_POSTER_RESOURCES)
        self.assertIn('hiddenRevision: store.hiddenSources.revision', LOCAL_POSTER_RESOURCES)
        self.assertIn('currentSite.provenance == $0.site.provenance', LOCAL_POSTER_RESOURCES)

if __name__ == '__main__':
    unittest.main(verbosity=2)
