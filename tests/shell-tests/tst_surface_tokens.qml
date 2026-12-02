import QtQuick
import QtTest
import qs.modules.common

/**
 * Semantic surface tokens must resolve to the theme's translucency-aware
 * layer colours. A call site that uses one of these tokens follows the
 * configured transparency instead of forcing an opaque fill.
 */
TestCase {
    id: testCase
    name: "SurfaceTokens"
    when: true

    function test_surface_roles_alias_the_layer_tokens() {
        compare(String(Appearance.colors.colSurfaceWindow), String(Appearance.colors.colUiBackground));
        compare(String(Appearance.colors.colSurfacePane), String(Appearance.colors.colLayer1));
        compare(String(Appearance.colors.colSurfacePaneHover), String(Appearance.colors.colLayer1Hover));
        compare(String(Appearance.colors.colSurfaceCard), String(Appearance.colors.colLayer2));
        compare(String(Appearance.colors.colSurfaceCardHover), String(Appearance.colors.colLayer2Hover));
        compare(String(Appearance.colors.colSurfacePopup), String(Appearance.colors.colLayer3));
        compare(String(Appearance.colors.colSurfacePopupHover), String(Appearance.colors.colLayer3Hover));
        compare(String(Appearance.colors.colSurfaceDialog), String(Appearance.colors.colLayer4));
        compare(String(Appearance.colors.colSurfaceDialogHover), String(Appearance.colors.colLayer4Hover));
    }

    function test_card_alpha_follows_content_transparency() {
        fuzzyCompare(Appearance.colors.colSurfaceCard.a, 1 - Appearance.contentTransparency, 0.001);
    }

    function test_legacy_popup_background_is_opaque_again() {
        compare(Appearance.colors.colUiPopupBackground.a, 1,
            "legacy popup callers outside Settings must stay opaque");
        verify(String(Appearance.colors.colUiPopupBackground) !== String(Appearance.colors.colSurfacePopup),
            "the legacy token must not alias the translucent Settings popup surface");
    }
}
