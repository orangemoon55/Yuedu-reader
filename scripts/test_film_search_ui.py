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

    def test_same_title_groups_keep_every_source_and_direct_play_quality(self):
        aggregation = (ROOT / "Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/FilmSearchAggregation.swift").read_text()
        destination = (UI / "LocalFilmGroupDestination.swift").read_text()
        self.assertIn("public static func titleKey(_ video: Video) -> String?", aggregation)
        self.assertIn("guard video.action == nil, !video.isFolder else { return nil }", aggregation)
        self.assertIn("video.name.precomposedStringWithCanonicalMapping", aggregation)
        self.assertIn("resources: resources", aggregation)
        self.assertIn("public static func bestLabel(for video: Video)", aggregation)
        self.assertIn("choices[resource.id] = choice", PRESENTATION)
        self.assertIn("choices: choices", PRESENTATION)
        self.assertIn("sourceOptions: sourceOptions", destination)
        self.assertIn("preferredFlag: selectedSource.preferredFlag", destination)
        self.assertIn("preferredEpisode: selectedSource.preferredEpisode", destination)
        self.assertIn("onSelectSource: { id in selectedResourceID = id }", destination)
        self.assertIn("VideoDetailView(", destination)
        self.assertNotIn("RouteLink {", destination)
        self.assertNotIn("autoPlayOnOpen: true", destination)

    def test_quality_sort_returns_an_integer_for_every_branch(self):
        destination = (UI / "LocalFilmGroupDestination.swift").read_text()
        # Quality ordering moved to FilmResourceQuality, shared by home/search/detail;
        # the destination must not maintain a second, stale sorter.
        self.assertNotIn("private func qualitySort(", destination)
        self.assertIn("FilmResourceQuality.best(for: resource.video)", destination)

    def test_shared_detail_surface_contains_inline_resource_section(self):
        detail = (UI / "SitesView.swift").read_text()
        catalog = between(detail, "struct CatalogDestination: View {", "/// A plugin setting")
        self.assertIn("LocalFilmSourceOption(", catalog)
        self.assertIn("sourceOptions: [option]", catalog)
        self.assertIn("VideoDetailView(video: video", catalog)
        mobile = between(detail, "private var mobileDetailPage", "private var localSourceGroups")
        self.assertIn("episodePanel", mobile)
        self.assertIn("localSourcePicker", mobile)
        picker = between(detail, "private var localSourcePicker", "private var mobileDetailTools")
        for token in ["播放资源：", "展开媒体信息", "detail.sources", "detail.source.mediaInfo"]:
            self.assertIn(token, picker)
        for token in ["return [\"4K\", \"其他\"].filter", "sourceOptions.map(\\.qualityGroup)"]:
            self.assertIn(token, detail)
        self.assertNotIn("decoderChoices", picker)


        model = (ROOT / "Packages/YingxiaFilmUI/Sources/YingxiaFilmCore/SearchModel.swift").read_text()
        self.assertIn("publicationRevision &+= 1; invalidateResults()", model)
        self.assertIn("publicationRevision == other.publicationRevision", PRESENTATION)
        self.assertIn("publicationRevision: model.publicationRevision", VIEW)

    def test_detail_type_label_handles_missing_source_metadata(self):
        detail = (UI / "SitesView.swift").read_text()
        tools = between(detail, "private var mobileDetailTools: some View", "private var mobileTMDBStatus:")
        self.assertIn('Text(tmdb.details.map { $0.mediaType == .movie ? "电影" : "剧集" } ?? mobileSourceMetadata.type ?? "")', tools)
        self.assertNotIn('mobileSourceMetadata.type!', tools)
        # Missing category is unknown, not an invented movie/series classification.
        self.assertNotRegex(tools, r'mobileSourceMetadata\.type\s*\?\?\s*"[^"\s]+"')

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
