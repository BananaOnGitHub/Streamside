"""Donor-free coordinate tests for the production SwiftUI player controls."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import zipfile

from build_progress import CommandFailed, StartupTimeout

SOURCES = ['native/swift/PlaybackDockLayout.swift','native/swift/PlaybackPresentation.swift','native/swift/PlaybackDock.swift','tests/native_frontend/swift/MiniPlayerFixture.swift','native/swift/TheatreChat.swift','native/swift/ChatComposer.swift','native/swift/ChatReplySwipe.swift','native/swift/ChatAvatars.swift','native/swift/TwitchChatMessages.swift','native/swift/ChatRichText.swift','native/swift/ChatCatalogues.swift','native/swift/ChatArtwork.swift','native/swift/TwitchGuestChat.swift','native/swift/ChannelProfileModel.swift','native/swift/ChannelProfileView.swift','native/swift/PanelMarkdown.swift','native/swift/PanelMarkdownView.swift','native/swift/PanelMarkdownLinkText.swift','native/swift/PanelLinkPreview.swift','native/swift/ProfileTabSwipe.swift','native/swift/ProfileAccent.swift','native/swift/ProfileNavigationController.swift','native/swift/ChannelImages.swift','native/swift/ProfileArtworkMenu.swift','native/swift/FollowedChannelRows.swift','native/swift/LiveRing.swift','native/swift/MeasuredStreamTitle.swift','native/swift/TitleHaptics.swift','tests/native_frontend/swift/ProfileFixture.swift','native/swift/StreamQualityPreferences.swift','native/swift/LocalTestStream.swift','native/swift/LocalTestStreamViews.swift','tests/native_frontend/swift/LocalTestEditorFixture.swift','tests/native_frontend/swift/RenderedFrameDirection.swift','native/swift/TheatrePlayback.swift','tests/native_frontend/swift/MarkedWarningFixture.swift','native/swift/MarkedContentGate.swift','native/swift/MarkedContentWarning.swift','native/swift/VerificationBadge.swift','native/swift/AnchoredPreviewController.swift', 'native/swift/ContextPreviewSession.swift', 'native/swift/QuickLookController.swift', 'tests/native_frontend/swift/ContextPreviewFixture.swift', 'native/swift/QuickLookPanel.swift', 'native/swift/StreamTags.swift', 'native/swift/ThumbnailActions.swift', 'native/swift/PlayerControls.swift', 'native/swift/PlayerCanvas.swift', 'native/swift/PlayerControlMotion.swift',
           'native/swift/NativeModels.swift', 'native/swift/StreamClock.swift',
           'tests/native_frontend/swift/PlayerInputApp.swift',
           'tests/native_frontend/swift/PlayerInputTests.swift']
EXPECTED = dict(passed=True, tests=9, styles=['glass', 'plain'], motion_frames=True,motion_sampling_scale=5,motion_pixels=True,motion_synchronized=True,motion_all_regions=True,motion_shared_travel=True,thumbnail_coordinates=True,preview_panel=True,source_anchored_preview=True,source_animation=True,hold_feedback=True,swipe_dismissal=True,verification_settings=True,real_video_clipping=True,marked_content=True,inline_consent=True,pending_watch=True,resolution_selection=True,channel_profile=True,profile_previews=True,chat_catch_up=True,chat_rich_text=True,mini_player_dock=True,profile_retained_playback=True,first_chatter_highlight=True,first_chatter_badge=True,chat_burst=True,theatre_zoom=True)


def project(root, stage):
    """Generate an SDK-only fixture project outside the source checkout."""
    stage.mkdir()
    folder=stage/'PlayerInput.xcodeproj';folder.mkdir()
    objects={};counter=0
    def obj(isa, **values):
        nonlocal counter
        counter+=1;key=f'{counter:024X}';objects[key]=dict(isa=isa,**values);return key
    app_product=obj('PBXFileReference',explicitFileType='wrapper.application',path='InputTest.app',sourceTree='BUILT_PRODUCTS_DIR')
    ui_product=obj('PBXFileReference',explicitFileType='wrapper.cfbundle',path='PlayerInputTests.xctest',sourceTree='BUILT_PRODUCTS_DIR')
    app_files=[];ui_files=[];refs=[];asset_files=[]
    for asset in sorted((root/'native/assets').glob('*.png')):
        ref=obj('PBXFileReference',lastKnownFileType='image.png',path=os.path.relpath(asset,stage),sourceTree='<group>')
        refs.append(ref);asset_files.append(obj('PBXBuildFile',fileRef=ref))
    for name in SOURCES:
        ref=obj('PBXFileReference',lastKnownFileType='sourcecode.swift',path=os.path.relpath(root/name,stage),sourceTree='<group>');refs.append(ref)
        build=obj('PBXBuildFile',fileRef=ref)
        (ui_files if name.endswith('PlayerInputTests.swift') else app_files).append(build)
    products=obj('PBXGroup',children=[app_product,ui_product],name='Products',sourceTree='<group>')
    group=obj('PBXGroup',children=refs+[products],sourceTree='<group>')
    common=dict(SDKROOT='iphonesimulator',IPHONEOS_DEPLOYMENT_TARGET='16.4',SWIFT_VERSION='5.0',SWIFT_ACTIVE_COMPILATION_CONDITIONS='SSN_DEVELOPMENT',
                SWIFT_TREAT_WARNINGS_AS_ERRORS='YES',CODE_SIGNING_ALLOWED='NO',TARGETED_DEVICE_FAMILY='1',GENERATE_INFOPLIST_FILE='YES')
    def configs(extra):
        return obj('XCConfigurationList',buildConfigurations=[obj('XCBuildConfiguration',name='Debug',buildSettings={**common,**extra})],defaultConfigurationIsVisible=0,defaultConfigurationName='Debug')
    project_configs=configs({})
    app_configs=configs(dict(PRODUCT_BUNDLE_IDENTIFIER='dev.streamside.playerinput',PRODUCT_NAME='InputTest',
        INFOPLIST_KEY_UILaunchScreen_Generation='YES'))
    ui_configs=configs(dict(PRODUCT_BUNDLE_IDENTIFIER='dev.streamside.playerinput.tests',PRODUCT_NAME='PlayerInputTests',TEST_TARGET_NAME='InputTest'))
    def phases(files):
        return [obj('PBXSourcesBuildPhase',buildActionMask=2147483647,files=files,runOnlyForDeploymentPostprocessing=0),
                obj('PBXFrameworksBuildPhase',buildActionMask=2147483647,files=[],runOnlyForDeploymentPostprocessing=0)]
    app=obj('PBXNativeTarget',name='InputTest',productName='InputTest',productReference=app_product,
        productType='com.apple.product-type.application',buildConfigurationList=app_configs,buildPhases=phases(app_files)+[obj('PBXResourcesBuildPhase',buildActionMask=2147483647,files=asset_files,runOnlyForDeploymentPostprocessing=0)],buildRules=[],dependencies=[])
    # Container proxy points back to the eventual PBXProject object.
    proxy=obj('PBXContainerItemProxy',containerPortal='',proxyType=1,remoteGlobalIDString=app,remoteInfo='InputTest')
    dependency=obj('PBXTargetDependency',target=app,targetProxy=proxy)
    ui=obj('PBXNativeTarget',name='PlayerInputTests',productName='PlayerInputTests',productReference=ui_product,
        productType='com.apple.product-type.bundle.ui-testing',buildConfigurationList=ui_configs,buildPhases=phases(ui_files),buildRules=[],dependencies=[dependency])
    root_id=obj('PBXProject',attributes=dict(LastUpgradeCheck='2660',TargetAttributes={ui:dict(TestTargetID=app)}),
        buildConfigurationList=project_configs,compatibilityVersion='Xcode 14.0',developmentRegion='en',knownRegions=['en','Base'],
        mainGroup=group,productRefGroup=products,projectDirPath='',projectRoot='',targets=[app,ui])
    objects[proxy]['containerPortal']=root_id
    (folder/'project.pbxproj').write_bytes(plistlib.dumps(dict(archiveVersion='1',classes={},objectVersion='56',objects=objects,rootObject=root_id)))
    schemes=folder/'xcshareddata/xcschemes';schemes.mkdir(parents=True)
    def ref(target,name):
        return f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target}" BuildableName="{name}" BlueprintName="{name.split(".")[0]}" ReferencedContainer="container:PlayerInput.xcodeproj"/>'
    app_ref=ref(app,'InputTest.app');ui_ref=ref(ui,'PlayerInputTests.xctest')
    (schemes/'PlayerInput.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2660" version="1.3">
<BuildAction parallelizeBuildables="NO" buildImplicitDependencies="YES"><BuildActionEntries>
<BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="YES">{app_ref}</BuildActionEntry>
<BuildActionEntry buildForTesting="YES" buildForRunning="NO" buildForProfiling="NO" buildForArchiving="NO" buildForAnalyzing="YES">{ui_ref}</BuildActionEntry>
</BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES" language="en" region="US">
<MacroExpansion>{app_ref}</MacroExpansion><Testables><TestableReference skipped="NO" parallelizable="NO">{ui_ref}</TestableReference></Testables>
</TestAction></Scheme>''')
    return folder


def preserve_failure_images(exported, archive):
    """Publish only bounded owned-fixture PNGs, never the entire result bundle."""
    files = {}; total = 0
    with zipfile.ZipFile(archive, 'w', compression=zipfile.ZIP_DEFLATED) as bundle:
        for path in sorted(exported.rglob('*.png')):
            if path.is_symlink() or not path.is_file():
                continue
            size = path.stat().st_size
            if len(files) >= 8 or size > 2 * 1024 * 1024 or total + size > 16 * 1024 * 1024:
                continue
            data = path.read_bytes()
            if not data.startswith(b'\x89PNG\r\n\x1a\n'):
                continue
            name = str(path.relative_to(exported))
            bundle.writestr(name, data); total += len(data)
            files[name] = dict(bytes=len(data), sha256=hashlib.sha256(data).hexdigest())
        bundle.writestr('manifest.json', json.dumps(dict(scope='donor-free simulator fixture failures only', files=files), indent=2))


# Xcode starts the runner and writes result bundles outside the XCTest case.
# Capture a bounded result bundle even after a failed assertion.
def suite_footer(outcome, failures):
    return (rf"^Test Suite 'Selected tests' {outcome} at [^\n]+\n"
            rf"[ \t]+Executed 1 test, with {failures} \(0 unexpected\)[^\n]*\n")


SELECTED_SUITE_PASSED = re.compile(suite_footer('passed', '0 failures'), re.MULTILINE)
SELECTED_SUITE_FAILED = re.compile(suite_footer('failed', '1 failure'), re.MULTILINE)
SELECTED_SUITE_FINISHED = re.compile(
    SELECTED_SUITE_PASSED.pattern + '|' + SELECTED_SUITE_FAILED.pattern, re.MULTILINE)
TEST_STARTUP_SECONDS = 150
RESULT_FINALIZATION_SECONDS = 240
# The two control styles exercise the same many-step clipboard/animation
# sequence. Remote accessibility stalls can exceed the ordinary case budget.
CASE_EXECUTION_SECONDS = {
    'testMarkedContentConsent': 600,
    'testPreviewPanelLayoutAndActions': 600,
    'testGlassControls': 450,
    'testPlainControls': 450,
}


def case_started(name):
    return re.compile(rf"^Test Case '-\[PlayerInputTests\.PlayerInputTests {re.escape(name)}\]' started\.\n", re.MULTILINE)


def run_controls_ui(root, stage, device, run):
    folder=project(root,stage/'player-input-ui')
    base=['xcodebuild','-project',str(folder),'-scheme','PlayerInput','-configuration','Debug',
          '-destination','id='+device,'-derivedDataPath',str(folder.parent/'DerivedData'),
          '-parallel-testing-enabled','NO','CODE_SIGNING_ALLOWED=NO']
    run(base+['build-for-testing'], label='Build player controls coordinate-test app')
    # Validate new theatre zoom and repeated profile regressions first. Each
    # remaining independent gate is still required for any usable artifact.
    names = ['testMiniPlayerDock', 'testChannelProfile', 'testChatCatchUp', 'testMarkedContentConsent',
             'testGlassControls', 'testPlainControls', 'testPreviewPanelLayoutAndActions', 'testThumbnailHoldAndTap', 'testProfilePreviews']
    outputs = []
    completed_failures = []
    failure_root = folder.parent/'failure-attachments'
    # Keep completed assertions, per-case deadlines and result bundles intact.
    # A single simulator reboot is allowed for a silent pre-execution stall,
    # not for a case failure, execution timeout or result-finalization timeout.
    recovered_startup = False
    for name in names:
        result_bundle=folder.parent/(name+'.xcresult')
        def execute(bundle):
            return run(base+['test-without-building', '-only-testing:PlayerInputTests/PlayerInputTests/'+name,
                              '-resultBundlePath', str(bundle)],
                         timeout=CASE_EXECUTION_SECONDS.get(name, 300),
                         label='Coordinate gate: '+name,
                         startup=(case_started(name), TEST_STARTUP_SECONDS),
                         finalization=(SELECTED_SUITE_FINISHED, RESULT_FINALIZATION_SECONDS))
        try:
            try:
                observed=execute(result_bundle)
            except StartupTimeout as error:
                # Any XCTest suite/case output means execution may have begun.
                # Never retry it, even if the expected start marker was missing.
                if recovered_startup or re.search(r"^\s*Test (?:Suite|Case) |\*\* TEST EXECUTE ", error.output, re.MULTILINE):
                    raise
                recovered_startup = True
                print('Silent XCTest startup timeout; rebooting owned simulator once before '+name, flush=True)
                run(['xcrun','simctl','shutdown',device], timeout=60, label='Recover stalled coordinate-test simulator: shutdown')
                run(['xcrun','simctl','boot',device], timeout=60, label='Recover stalled coordinate-test simulator: boot')
                run(['xcrun','simctl','bootstatus',device,'-b'], timeout=150, label='Recover stalled coordinate-test simulator: readiness')
                # Leave the incomplete first bundle untouched and retain the
                # original timeout in the streamed log.
                result_bundle=folder.parent/(name+'-startup-recovery.xcresult')
                observed=execute(result_bundle)
            if not re.search(r"Test Case .*"+name+r".* passed", observed):
                raise ValueError('Player coordinate test did not pass: '+name)
            if not SELECTED_SUITE_PASSED.search(observed + "\n"):
                raise ValueError('Exactly one successful coordinate test must execute: '+name)
            outputs.append(observed)
        except Exception as error:
            exported=failure_root/name
            try:
                failure_root.mkdir(exist_ok=True)
                run(['xcrun','xcresulttool','export','attachments','--path',str(result_bundle),'--output-path',str(exported)],
                    timeout=45, label='Export owned simulator failure screenshots: '+name)
                preserve_failure_images(failure_root, root/'output/player-input-failure.zip')
            except Exception as evidence_error:
                print('Failure screenshot export unavailable: '+str(evidence_error), flush=True)
            # A normal, finalized single-case XCTest assertion failure is
            # conclusive. Preserve it and gather independent later results
            # on their fresh app launches; it can NEVER authorize packaging.
            # Timeouts, crashed/ambiguous suites and infrastructure failures
            # still terminate immediately rather than reuse an unclean runner.
            if (isinstance(error, CommandFailed) and error.code == 65
                    and case_started(name).search(error.output)
                    and re.search(r"^Test Case '-\[PlayerInputTests\.PlayerInputTests "+re.escape(name)+r"\]' failed", error.output, re.MULTILINE)
                    and SELECTED_SUITE_FAILED.search(error.output + "\n")):
                completed_failures.append(name)
                print('Completed failed coordinate case: '+name+'; continuing independent validation (build will fail)', flush=True)
                continue
            raise
    if completed_failures:
        raise RuntimeError('Required coordinate cases failed: '+', '.join(completed_failures)+'; no components accepted')
    observed='\n'.join(outputs)
    if observed.count('PLAYER_CLIPBOARD PASS:') != 2:
        raise ValueError('Both real Copy Link and system-share paste round trips must pass')
    if observed.count('PLAYER_RESOLUTION PASS:') != 2:
        raise ValueError('Both native resolution picker interaction checks must pass')
    if observed.count('PLAYER_MOTION_CHECKS PASS:') != 2:
        raise ValueError('Both rendered-motion fixture checks must pass')
    if observed.count('PLAYER_OPACITY_PIXELS PASS:') != 2:
        raise ValueError('Both rendered opacity pixel checks must pass')
    if 'THUMBNAIL_COORDINATES PASS:' not in observed:
        raise ValueError('Actual thumbnail hold/tap/scroll checks must pass')
    if 'THUMBNAIL_LIFT PASS:' not in observed:
        raise ValueError('Rendered thumbnail enlargement before preview admission must pass')
    if 'PREVIEW_PANEL PASS:' not in observed:
        raise ValueError('Actual interactive preview sizing/menu/scroll checks must pass')
    if 'PREVIEW_SWIPES PASS:' not in observed or 'VERIFICATION_SETTINGS PASS:' not in observed:
        raise ValueError('Swipe dismissal and verification-settings UI checks must pass')
    if 'CONTEXT_VIDEO PASS:' not in observed:
        raise ValueError('Actual changing decoded video and clipping checks must pass')
    if 'LOCAL_TEST_EDITOR PASS:' not in observed:
        raise ValueError('Actual development test stream editor create/remove must pass')
    if 'MARKED_PENDING_WATCH PASS:' not in observed:
        raise ValueError('Pending preview Watch must retain consent without starting media')
    if 'MARKED_CONTENT_UI PASS:' not in observed:
        raise ValueError('Actual marked-content consent UI must pass')
    if 'CHANNEL_PROFILE_UI PASS:' not in observed:
        raise ValueError('Production channel profile interaction checks must pass')
    if 'PROFILE_PREVIEWS PASS:' not in observed:
        raise ValueError('Profile link and artwork previews must pass')
    if 'CHAT_REPLY PASS:' not in observed:
        raise ValueError('Chat reply gesture and submission evidence missing')
    if 'CHAT_RICH_TEXT PASS:' not in observed:
        raise ValueError('Chat artwork decoder and inline rendering check must pass')
    if 'CHAT_CATCH_UP PASS:' not in observed:
        raise ValueError('Chat reading, catch-up and player info layout validation must pass')
    if 'MINI_PLAYER_DOCK PASS:' not in observed:
        raise ValueError('Mini-player dock interaction and surface continuity must pass')
    if 'PROFILE_RETAINED_PLAYBACK PASS:' not in observed or 'FIRST_CHATTER_HIGHLIGHT PASS:' not in observed:
        raise ValueError('Retained-profile playback and rendered first-chatter highlighting must pass')
    if 'CHAT_BURST PASS:' not in observed or 'FIRST_CHATTER_BADGE PASS:' not in observed or 'THEATRE_ZOOM PASS:' not in observed:
        raise ValueError('Burst delivery, first-chatter badge and real theatre zoom must pass')
    return dict(EXPECTED)
