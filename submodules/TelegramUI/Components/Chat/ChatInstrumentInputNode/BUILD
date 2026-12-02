load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

swift_library(
    name = "ChatInstrumentInputNode",
    module_name = "ChatInstrumentInputNode",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
        "//submodules/Display",
        "//submodules/AsyncDisplayKit",
        "//submodules/SSignalKit/SwiftSignalKit",
        "//submodules/AccountContext",
        "//submodules/TelegramAudio",
        "//submodules/OpusBinding",
        "//submodules/AudioWaveform",
        "//submodules/ChatPresentationInterfaceState",
        "//submodules/TelegramUI/Components/ChatInputNode",
        "//submodules/ComponentFlow",
        "//submodules/TelegramUI/Components/GlassBackgroundComponent",
        "//submodules/AppBundle",
    ],
    visibility = [
        "//visibility:public",
    ],
)
