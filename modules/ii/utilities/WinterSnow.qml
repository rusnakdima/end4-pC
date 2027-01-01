pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Particles
import Quickshell
import Quickshell.Wayland
import qs
import qs.modules.common

/**
 * Full-screen seasonal particle overlay over every monitor while seasonal
 * mode (`Persistent.states.winter.enable`) is on:
 *   - winter: falling snowflakes
 *   - spring: drifting sakura petals
 *   - summer: floating golden pollen / glowing fireflies
 *   - autumn: fluttering maple leaves
 */
Scope {
    id: root

    Variants {
        model: Quickshell.screens

        delegate: Loader {
            id: snowLoader
            required property var modelData
            active: Persistent.states.winter.enable

            sourceComponent: PanelWindow {
                id: window

                readonly property string season: GlobalStates.activeSeason
                readonly property bool isWinter: season === "winter"
                readonly property bool isSpring: season === "spring"
                readonly property bool isSummer: season === "summer"
                readonly property bool isAutumn: season === "autumn"

                screen: snowLoader.modelData
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                exclusiveZone: 0
                WlrLayershell.namespace: "quickshell:winterSnow"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }
                mask: Region { item: null }

                ParticleSystem {
                    id: snow
                    anchors.fill: parent
                    running: Persistent.states.winter.enable
                }

                // Clear in-flight particles when switching seasons so old
                // sprites do not linger or get re-tinted mid-air.
                onSeasonChanged: {
                    snow.reset()
                }

                Emitter {
                    system: snow
                    anchors {
                        top: parent.top
                        bottom: window.isSummer ? parent.bottom : undefined
                        left: parent.left
                        right: parent.right
                    }
                    height: window.isSummer ? parent.height : 1
                    emitRate: window.isSpring ? 9
                        : window.isSummer ? 6
                        : window.isAutumn ? 8
                        : 12
                    lifeSpan: window.isSpring ? 14000
                        : window.isSummer ? 6500
                        : window.isAutumn ? 13000
                        : 12000
                    lifeSpanVariation: window.isSummer ? 2500 : 4000
                    size: window.isSpring ? 12
                        : window.isSummer ? 12
                        : window.isAutumn ? 15
                        : 10
                    sizeVariation: window.isSpring ? 6
                        : window.isSummer ? 6
                        : window.isAutumn ? 7
                        : 8
                    velocity: AngleDirection {
                        angle: window.isSpring ? 112
                            : window.isSummer ? 270
                            : window.isAutumn ? 100
                            : 90
                        angleVariation: window.isSpring ? 16
                            : window.isSummer ? 180
                            : window.isAutumn ? 24
                            : 10
                        magnitude: window.isSpring ? 56
                            : window.isSummer ? 16
                            : window.isAutumn ? 62
                            : 70
                        magnitudeVariation: window.isSpring ? 20
                            : window.isSummer ? 10
                            : window.isAutumn ? 22
                            : 30
                    }
                    acceleration: PointDirection {
                        y: window.isSummer ? 0 : (window.isSpring ? 3 : 6)
                        yVariation: window.isSummer ? 2 : (window.isSpring ? 3 : 6)
                    }
                }

                // Sideways drift / gentle flutter.
                Wander {
                    system: snow
                    xVariance: window.isSpring ? 110
                        : window.isSummer ? 45
                        : window.isAutumn ? 130
                        : 60
                    yVariance: window.isSummer ? 45 : 0
                    pace: window.isSpring ? 450
                        : window.isSummer ? 900
                        : window.isAutumn ? 550
                        : 700
                }

                ImageParticle {
                    system: snow
                    source: window.isSpring ? Quickshell.shellPath("assets/icons/petal-symbolic.svg")
                        : window.isSummer ? Quickshell.shellPath("assets/icons/firefly-symbolic.svg")
                        : window.isAutumn ? Quickshell.shellPath("assets/icons/leaf-symbolic.svg")
                        : Quickshell.shellPath("assets/icons/snowflake-symbolic.svg")
                    // Snow stays white in both light and dark mode; other
                    // seasons use their own natural palettes.
                    color: window.isSpring ? "#ffd6e0"
                        : window.isSummer ? (Appearance.m3colors.darkmode ? "#d9ff70" : "#ffe066")
                        : window.isAutumn ? "#e0702a"
                        : "#ffffff"
                    colorVariation: window.isSpring ? 0.12
                        : window.isSummer ? 0.12
                        : window.isAutumn ? 0.25
                        : 0.0
                    alpha: window.isSummer ? 0.78 : (window.isAutumn ? 0.92 : 0.85)
                    alphaVariation: window.isSummer ? 0.28 : 0.35
                    autoRotation: !window.isSummer
                    rotationVariation: window.isSummer ? 0 : 180
                    rotationVelocityVariation: window.isSpring ? 55
                        : window.isSummer ? 0
                        : window.isAutumn ? 40
                        : 20
                    // Built-in fade in/out over the particle's life. A custom
                    // affector used to do this, but it computed progress from
                    // the particle's birth time and emptied the screen after
                    // one lifespan.
                    entryEffect: ImageParticle.Fade
                }
            }
        }
    }
}
