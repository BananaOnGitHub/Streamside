"""Owned build input allowlist. Donors and signing material are never inputs."""
import hashlib
import json


def build_inputs(root, header, mode, proof, revision):
    names = ["native/" + name for name in (
        "SSNLaunch.c", "SSNLaunch.h", "SSNLaunchPreferences.m", "SSNCore.c", "SSNCore.h", "SSNIntegration.c", "SSNIntegration.h",
        "SSNWindowOwnership.h", "SSNWindowOwnership.m", "SSNSessionPolicy.h",
        "SSNContentLabels.h", "SSNContentLabels.m", "SSNContentLabelsRequest.h", "SSNContentLabels.c",
        "SSNProfileDiagnostics.h", "SSNProfile.h", "SSNProfile.m", "SSNProfileRequest.h", "SSNProfileRequest.c",
        "SSNAdBlock.h", "SSNAdBlock.m", "SSNPlayback.h", "SSNPlayback.m", "SSNPlaybackRequest.h", "SSNPlaybackRequest.c",
        "SSNAccount.c", "SSNFeed.c", "SSNFeed.h", "SSNSwiftABI.h", "SSNObjC.h", "SSNNativeBridge.h", "SSNNativeBridge.m")]
    names += [str(p.relative_to(root)) for p in sorted((root / "native/swift").glob("*.swift"))]
    names += [str(p.relative_to(root)) for p in sorted((root / "native/assets").glob("*.png"))]
    names += ["tools/native_frontend/apple_worker.py", "tools/native_frontend/simulator_environment.py", "tools/native_frontend/build_progress.py", "tools/native_frontend/controls_ui.py", "tests/native_frontend/abi_calls.c",
              "tests/native_frontend/swift/ModelsTests.swift", "tests/native_frontend/swift/MiniPlayerFixture.swift", "tests/native_frontend/swift/LocalTestEditorFixture.swift", "tests/native_frontend/swift/RenderedFrameDirection.swift", "tests/native_frontend/swift/PlaybackAdmissionTests.swift", "tests/native_frontend/swift/ClockTests.swift", "tests/native_frontend/swift/QuickLookTests.swift", "tests/native_frontend/swift/ContextPreviewFixture.swift", "tests/native_frontend/swift/PlayerInputApp.swift", "tests/native_frontend/swift/MarkedWarningFixture.swift", "tests/native_frontend/swift/PlayerInputTests.swift", "tests/native_frontend/ownership_test.m", "tests/native_frontend/playback_test.m", "tests/native_frontend/launch_test.m"]
    names += ["native/shared/TASVAFT.h", "native/shared/TASVAFTBlank.h", "native/shared/TASDiagnostics.h", "native/shared/TASDiagnosticPolicy.h", "tests/native_frontend/profile_test.m", "tests/native_frontend/swift/ProfileTests.swift", "tests/native_frontend/swift/ProfileFixture.swift", "tests/native_frontend/adblock_test.m", "tests/native_frontend/content_labels_test.m"]
    inputs = {name: (root / name).read_bytes() for name in names}
    inputs["generated/SSNBuild.h"] = header.read_bytes()
    config = dict(mode=mode, proof_id=proof, source_revision=revision,
                  toolchain=json.loads((root / "native/apple-toolchain.json").read_text()),
                  inputs={name: hashlib.sha256(data).hexdigest() for name, data in inputs.items()})
    inputs["config.json"] = (json.dumps(config, indent=2) + "\n").encode()
    return inputs
