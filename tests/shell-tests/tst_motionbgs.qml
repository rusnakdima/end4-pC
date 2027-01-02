import QtQuick
import QtTest
import Quickshell
import qs.services

TestCase {
    id: testCase
    name: "MotionBGs"
    when: true

    function init() {
        MotionBGs.query = "";
        MotionBGs.category = "";
        MotionBGs.page = 1;
        MotionBGs.hasMore = false;
        MotionBGs.results.clear();
        MotionBGs._seenUrls = ({});
        MotionBGs._downloadQueue = [];
        MotionBGs.loading = false;
        MotionBGs.error = "";
    }

    function test_the_service_defaults() {
        compare(MotionBGs.query, "");
        compare(MotionBGs.category, "");
        verify(MotionBGs.categories.length >= 10);
        compare(MotionBGs.page, 1);
        compare(MotionBGs.hasMore, false);
        compare(MotionBGs.results.count, 0);
        compare(MotionBGs.loading, false);
        compare(MotionBGs.error, "");
    }

    function test_meta_sets_has_more_without_adding_a_card() {
        MotionBGs.loading = true;
        MotionBGs._acceptLine(MotionBGs._requestSerial,
            JSON.stringify({ meta: { page: 1, hasMore: true } }));
        compare(MotionBGs.hasMore, true);
        compare(MotionBGs.results.count, 0);
        MotionBGs.loading = false;
    }

    function test_duplicate_lines_are_ignored() {
        MotionBGs.loading = true;
        const line = JSON.stringify({
            id: "10585",
            thumb: "https://example.test/thumb.jpg",
            video: "https://example.test/preview.mp4",
            title: "Sample",
            quality: "4K",
            url: "https://example.test/sample",
            source: ""
        });
        MotionBGs._acceptLine(MotionBGs._requestSerial, line);
        MotionBGs._acceptLine(MotionBGs._requestSerial, line);
        compare(MotionBGs.results.count, 1);
        MotionBGs.loading = false;
    }

    function test_download_queue_orders_qualities_and_appends_preview_last() {
        const queue = MotionBGs._buildDownloadQueue([
            { url: "https://example.test/dl/4k/1", label: "4K (3840x2160)" },
            { url: "https://example.test/dl/hd/1", label: "HD (1920x1080)" },
            { url: "https://example.test/dl/hd/1", label: "HD duplicate" }
        ], "https://example.test/media/1/clip.960x540.mp4");
        compare(queue.length, 3);
        compare(queue[0].url, "https://example.test/dl/4k/1");
        compare(queue[1].url, "https://example.test/dl/hd/1");
        compare(queue[2].url, "https://example.test/media/1/clip.960x540.mp4");
        compare(queue[2].label, "preview");
    }
}
