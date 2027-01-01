import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: page
    readonly property var networkOptions: Config.options.networking
readonly property var searchOptions: Config.options.search
    forceWidth: true
    
    ColumnLayout {
        id: mainLayout 
        Layout.fillWidth: true   
        Layout.fillHeight: true
        spacing: 20

        ContentSection {
            icon: "neurology"
            shape: MaterialShape.Shape.Ghostish
            title: Translation.tr("AI")

            MaterialTextArea {
                Layout.fillWidth: true
                placeholderText: Translation.tr("System prompt")
                text: Config.options.ai.systemPrompt
                wrapMode: TextEdit.Wrap
                onTextChanged: {
                    Qt.callLater(() => {
                        Config.options.ai.systemPrompt = text;
                    });
                }
            }

            GroupedList {
                ConfigSelectionArray {
                    text: Translation.tr("Default AI provider")
                    icon: "neurology"
                    showTooltips: true
                    currentValue: Config.options.ai.defaultProvider
                    onSelected: newValue => {
                        Config.options.ai.defaultProvider = newValue;
                        Ai.refreshLocalModels();
                        Qt.callLater(() => Ai.setModel(Ai.preferredModelId()));
                    }
                    options: [
                        { icon: "wand_stars",      tooltip: Translation.tr("Auto (local first)"), value: "auto" },
                        { icon: "smart_toy",       tooltip: "Ollama",                             value: "ollama" },
                        { icon: "model_training",  tooltip: "LM Studio",                          value: "lmstudio" },
                        { icon: "dns",             tooltip: "vLLM",                               value: "vllm" },
                        { icon: "wand_stars",      tooltip: "Gemini",                             value: "gemini" },
                        { icon: "psychology",      tooltip: "Mistral",                            value: "mistral" }
                    ]
                }
                ConfigTextArea {
                    id: ollamaEndpointField
                    Layout.fillWidth: true
                    fieldWidth: 360
                    buttonIcon: "smart_toy"
                    text: Translation.tr("Ollama endpoint")
                    value: Config.options.ai.ollamaEndpoint
                    onValueChanged: ollamaEndpointDebounce.restart()
                    Timer {
                        id: ollamaEndpointDebounce
                        interval: 600
                        repeat: false
                        onTriggered: { Config.options.ai.ollamaEndpoint = ollamaEndpointField.value; Ai.refreshLocalModels(); }
                    }
                }
                ConfigTextArea {
                    id: lmStudioEndpointField
                    Layout.fillWidth: true
                    fieldWidth: 360
                    buttonIcon: "model_training"
                    text: Translation.tr("LM Studio endpoint")
                    value: Config.options.ai.lmStudioEndpoint
                    onValueChanged: lmStudioEndpointDebounce.restart()
                    Timer {
                        id: lmStudioEndpointDebounce
                        interval: 600
                        repeat: false
                        onTriggered: { Config.options.ai.lmStudioEndpoint = lmStudioEndpointField.value; Ai.refreshLocalModels(); }
                    }
                }
            }
        }


        ContentSection {
            icon: "music_cast"
            shape: MaterialShape.Shape.Oval
            title: Translation.tr("Music Recognition")

            GroupedList {
                ConfigSpinBox {
                    icon: "timer_off"
                    text: Translation.tr("Total duration timeout (s)")
                    value: Config.options.musicRecognition.timeout
                    from: 10
                    to: 100
                    stepSize: 2
                    onValueChanged: {
                        Config.options.musicRecognition.timeout = value;
                    }
                }
                ConfigSpinBox {
                    icon: "av_timer"
                    text: Translation.tr("Polling interval (s)")
                    value: Config.options.musicRecognition.interval
                    from: 2
                    to: 10
                    stepSize: 1
                    onValueChanged: {
                        Config.options.musicRecognition.interval = value;
                    }
                }
            }
        }

        ContentSection {
            icon: "speech_to_text"
            shape: MaterialShape.Shape.Oval
            title: Translation.tr("Speech to Text")

            GroupedList {
                ConfigSwitch {
                    buttonIcon: "speech_to_text"
                    text: Translation.tr("Enable speech to text")
                    checked: Config.options.stt.enabled
                    onCheckedChanged: {
                        Config.options.stt.enabled = checked;
                    }
                }
                ConfigComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "mic"
                    text: Translation.tr("Microphone")
                    fieldWidth: 200
                    fixedWidth: true
                    model: {
                        const list = [{ displayName: Translation.tr("System default"), icon: "mic", value: "" }];
                        const devices = Audio.inputDevices;
                        for (let i = 0; i < devices.length; i++) {
                            list.push({
                                displayName: Audio.friendlyDeviceName(devices[i]),
                                icon: "mic",
                                value: devices[i].name
                            });
                        }
                        return list;
                    }
                    currentValue: Config.options.stt.source
                    onSelected: newValue => {
                        Config.options.stt.source = newValue;
                    }
                }
                ConfigComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "tune"
                    text: Translation.tr("Engine")
                    fieldWidth: 200
                    fixedWidth: true
                    model: [
                        { displayName: Translation.tr("Parakeet (T3 Code)"), icon: "graphic_eq", value: "parakeet" },
                        { displayName: Translation.tr("Faster Whisper"), icon: "model_training", value: "faster-whisper" }
                    ]
                    currentValue: Config.options.stt.engine
                    onSelected: newValue => {
                        Config.options.stt.engine = newValue;
                    }
                }
                ConfigComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "model_training"
                    text: Translation.tr("Model")
                    fieldWidth: 200
                    fixedWidth: true
                    model: SettingsQuickControls.sttModels
                    currentValue: Config.options.stt.model
                    onSelected: newValue => {
                        Config.options.stt.model = newValue;
                    }
                }
                ConfigComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "language"
                    text: Translation.tr("Language")
                    fieldWidth: 200
                    fixedWidth: true
                    searchable: true
                    model: SettingsQuickControls.sttLanguages
                    currentValue: Config.options.stt.language
                    onSelected: newValue => {
                        Config.options.stt.language = newValue;
                    }
                }
                ConfigComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "memory"
                    text: Translation.tr("Inference device")
                    fieldWidth: 200
                    fixedWidth: true
                    model: SettingsQuickControls.sttDevices
                    currentValue: Config.options.stt.device
                    onSelected: newValue => {
                        Config.options.stt.device = newValue;
                    }
                }
                ConfigComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "speed"
                    text: Translation.tr("Compute type")
                    fieldWidth: 200
                    fixedWidth: true
                    model: SettingsQuickControls.sttComputeTypes
                    currentValue: Config.options.stt.computeType
                    onSelected: newValue => {
                        Config.options.stt.computeType = newValue;
                    }
                }
                ConfigComboBox {
                    Layout.fillWidth: true
                    buttonIcon: "send"
                    text: Translation.tr("Output")
                    fieldWidth: 200
                    fixedWidth: true
                    model: SettingsQuickControls.sttOutputModes
                    currentValue: Config.options.stt.output
                    onSelected: newValue => {
                        Config.options.stt.output = newValue;
                    }
                }
                ConfigSpinBox {
                    icon: "timer"
                    text: Translation.tr("Max recording time (s)")
                    value: Config.options.stt.maxSeconds
                    from: 10
                    to: 600
                    stepSize: 10
                    onValueChanged: {
                        Config.options.stt.maxSeconds = value;
                    }
                }
                ConfigSwitch {
                    buttonIcon: "graphic_eq"
                    text: Translation.tr("Live dictation (type while speaking)")
                    checked: Config.options.stt.streaming
                    onCheckedChanged: {
                        Config.options.stt.streaming = checked;
                    }
                }
            }
        }





        ContentSection {
            icon: "weather_mix"
            shape: MaterialShape.Shape.Pill
            title: Translation.tr("Weather")
            GroupedList {
                ConfigSwitch {
                    buttonIcon: "assistant_navigation"
                    text: Translation.tr("Enable GPS based location")
                    checked: Config.options.bar.weather.enableGPS
                    onCheckedChanged: {
                        Config.options.bar.weather.enableGPS = checked;
                    }
                }
                ConfigSwitch {
                    buttonIcon: "thermometer"
                    text: Translation.tr("Fahrenheit unit")
                    checked: Config.options.bar.weather.useUSCS
                    onCheckedChanged: {
                        Config.options.bar.weather.useUSCS = checked;
                    }
                }
                ConfigSpinBox {
                    icon: "av_timer"
                    text: Translation.tr("Polling interval (m)")
                    value: Config.options.bar.weather.fetchInterval
                    from: 5
                    to: 50
                    stepSize: 5
                    onValueChanged: {
                        Config.options.bar.weather.fetchInterval = value;
                    }
                }
                ConfigTextArea {
                    id: cityField
                    Layout.fillWidth: true
                    buttonIcon: "location_city"
                    text: Translation.tr("City name")
                    value: Config.options.bar.weather.city
                    onValueChanged: cityDebounceTimer.restart()

                    Timer {
                        id: cityDebounceTimer
                        interval: 1000
                        running: false
                        onTriggered: Config.options.bar.weather.city = cityField.value
                    }
                }
            }
        }
        WorldMap {
            Layout.fillWidth: true
            Layout.preferredHeight: 300
        }
    }
}
