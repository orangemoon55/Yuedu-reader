#!/usr/bin/env python3
"""Local, dependency-free SOURCE checks. These do not compile or execute SwiftUI."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
UI = ROOT / "Packages/YingxiaFilmUI/Sources/YingxiaFilmUI/Upstream"
VIEW = (UI / "DiscoveryView.swift").read_text()
PRESENTATION = (UI / "LocalFilmSearchPresentation.swift").read_text()
RESULTS = (UI / "LocalFilmSearchResults.swift").read_text()
DESTINATION = (UI / "LocalFilmGroupDestination.swift").read_text()
DETAIL = (UI / "SitesView.swift").read_text()
RESOURCES = (UI / "LocalFilmResourcesView.swift").read_text()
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
        options = between(DESTINATION, 'private var sourceOptions:', 'private var sites:')
        for token in ('group.resources.map', 'id: resource.id, video: resource.video, site: resource.site',
                      'origin: origin, jarURL: jarURL'):
            self.assertIn(token, options)
        self.assertIn('CatalogClient(site: site, origin: origin, jarURL: jarURL)', DESTINATION)
        route = between(DESTINATION, 'var body: some View {', '.accessibilityIdentifier("search.titleGroup.')
        for token in ('VideoDetailView(', 'video: selectedSource.video', 'client: selectedSource.client',
                      'autoPlayOnOpen: false', 'sourceOptions: sourceOptions', 'sourceSites: sites',
                      'selectedSourceID: selectedSource.id', 'onSelectSource: { id in selectedResourceID = id }',
                      'onSelectSite: selectSite', '.id("\\(group.id)#\\(selectedSource.id)")'):
            self.assertIn(token, route)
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
        self.assertRegex(mobile, r'header\s+localSourcePicker\s+if detail != nil\s*\{\s*episodePanel')
        self.assertIn('else if let error { errorCard(error)', mobile)
        self.assertIn('else { DetailSkeleton() }', mobile)
        self.assertNotRegex(mobile, r'\.disabled\((?:busy|detail == nil)\)')
        picker = between(DETAIL, 'private var localSourcePicker:', 'private var mobileDetailTools:')
        for token in ('LocalFilmResourcesView(options: sourceOptions, sites: sourceSites',
                      'selectedID: selectedSourceID', 'selectResource: select, selectSite: onSelectSite'):
            self.assertIn(token, picker)
        self.assertNotRegex(picker, r'\bbusy\b|if let detail|\.disabled\(')

    def test_source_site_count_then_work_resources_use_real_selection(self):
        sites = between(DESTINATION, 'private var sites:', 'private var activeSiteID:')
        self.assertIn('counts[option.site.id, default: 0] += 1', sites)
        select = between(DESTINATION, 'private func selectSite(', 'var body: some View {')
        self.assertIn('sourceOptions.first(where: { $0.site.id == id })', select)
        self.assertIn('selectedResourceID = first.id', select)
        self.assertIn('return options.filter { $0.site.id == siteID }', RESOURCES)
        self.assertIn('guard let siteID = selected?.site.id', RESOURCES)
        self.assertLess(RESOURCES.index('ForEach(sites)'), RESOURCES.index('ForEach(visibleOptions)'))
        for token in ('Text("\\(site.name) \\(site.count)")', 'selectSite(site.id)',
                      'selectResource(option.id)', 'Text(option.resourceTitle)', 'Text(option.label)',
                      'detail.sourceSite.', 'detail.source.', 'detail.sources', 'detail.source.mediaInfo'):
            self.assertIn(token, RESOURCES)
        self.assertNotRegex(RESOURCES, r'qualityGroup|decoderChoices|preferredEpisode|preferredFlag|\.play\(')
        # Search-resource cards do not fabricate file/line rows: those are detail-backed.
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
        self.assertIn("retry: detail == nil ? { startRequest { await loadDetailAndAutoPlay() } } : nil", detail)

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


if __name__ == '__main__':
    unittest.main(verbosity=2)
