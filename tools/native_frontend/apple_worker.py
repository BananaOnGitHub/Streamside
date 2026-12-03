"""Compile only transferred sources on macOS. No donor or Git database required."""
import hashlib
import json
import os
import platform
import plistlib
from pathlib import Path
import sys
from build_progress import run_logged, command_title


def main():
    root=Path(sys.argv[1]).resolve()
    config=json.loads((root/'config.json').read_text())
    for name,digest in config['inputs'].items():
        if hashlib.sha256((root/name).read_bytes()).hexdigest()!=digest:
            raise ValueError('Transferred build input mismatch: '+name)
    output=root/'output';output.mkdir(exist_ok=True)
    mode_name = "Native frontend" if config['mode']=='native' else "Original-startup control"
    print(f"Building {mode_name}: source {config['source_revision']}; {len(config['inputs'])} owned inputs verified", flush=True)
    def run(args, timeout=240, label=None, *, startup=None, finalization=None):
        return run_logged(args, cwd=root, log_path=output/'build.log', timeout=timeout,
                          label=mode_name + " / " + (label or command_title(args)),
                          summary=label is not None, startup=startup, finalization=finalization)
    sdk=run(['xcrun','--sdk','iphoneos','--show-sdk-path'])
    info={'xcode':run(['xcodebuild','-version']),'swift':run(['swift','--version']),
          'sdk_path':sdk,'sdk_version':run(['xcrun','--sdk','iphoneos','--show-sdk-version']),
          'macos':run(['sw_vers']),'target':'arm64-apple-ios16.4','mode':config['mode'],
          'proof_id':config['proof_id'],'source_revision':config['source_revision'],
          'transferred_inputs':config['inputs']}
    expected=config['toolchain']
    if info['xcode'] != 'Xcode '+expected['xcode_version']+'\nBuild version '+expected['xcode_build']:
        raise ValueError('Selected Xcode does not match native/apple-toolchain.json: '+info['xcode'])
    if info['sdk_version'] != expected['iphoneos_sdk']:
        raise ValueError('Selected iPhoneOS SDK does not match the pinned toolchain')
    info['runner_image']=dict(version=os.environ.get('ImageVersion'),name=os.environ.get('ImageOS'))
    info['github_run']=dict(id=os.environ.get('GITHUB_RUN_ID'),attempt=os.environ.get('GITHUB_RUN_ATTEMPT'),
                            repository=os.environ.get('GITHUB_REPOSITORY'))
    (output/'compiler.json').write_text(json.dumps(info,indent=2)+'\n')
    common=['-target','arm64-apple-ios16.4','-isysroot',sdk,'-Os','-fblocks','-Wall','-Wextra','-Werror',
            '-fvisibility=hidden','-DSSN_DEV_LAUNCH_SELECTOR='+str(int(config['mode']=='native')),'-Inative','-Inative/shared','-Igenerated','-Ioutput','-DSSN_NATIVE='+str(int(config['mode']=='native'))]
    development=['-DSSN_DEVELOPMENT'] if config['mode']=='native' else []
    info['development_tools']=bool(development)
    swift=['native/swift/'+p.name for p in sorted((root/'native/swift').glob('*.swift'))]
    run(['xcrun','swiftc','-target','arm64-apple-ios16.4','-sdk',sdk,'-O','-swift-version','5','-warnings-as-errors',
         '-module-name','StreamsideNativeProof','-import-objc-header','native/SSNNativeBridge.h',
         '-emit-objc-header-path','output/SSNSwiftUI-Swift.h','-emit-object','-whole-module-optimization',
         '-o','output/SwiftFrontend.o']+development+swift, label='Compile SwiftUI frontend for iPhone')
    objects=['output/SwiftFrontend.o']
    for name in ['SSNProfileRequest.c','SSNProfile.m','SSNContentLabels.c','SSNContentLabels.m','SSNAdBlock.m','SSNLaunch.c','SSNLaunchPreferences.m','SSNCore.c','SSNIntegration.c','SSNAccount.c','SSNFeed.c','SSNPlaybackRequest.c','SSNPlayback.m','SSNNativeBridge.m','SSNWindowOwnership.m']:
        obj='output/'+name+'.o'
        run(['xcrun','clang']+common+(['-fobjc-arc'] if name in ['SSNWindowOwnership.m','SSNAdBlock.m'] else [])+['-c','native/'+name,'-o',obj])
        objects.append(obj)
    # Compile the existing ABI caller fixture with the Apple compiler as well;
    # Ubuntu emulates its argument registers against the existing ABI tests.
    run(['xcrun','clang']+common+['-c','tests/native_frontend/abi_calls.c','-o','output/apple-abi.o'])
    binary='output/StreamsideNativeProof'
    run(['xcrun','swiftc','-target','arm64-apple-ios16.4','-sdk',sdk,'-emit-library','-o',binary]+objects+
        ['-framework','SwiftUI','-framework','UIKit','-framework','Foundation','-framework','Combine','-framework','ImageIO','-framework','CoreHaptics','-framework','AVFAudio','-framework','AVKit','-framework','CoreMedia','-framework','CoreVideo','-framework','CoreImage','-framework','CoreGraphics','-framework','QuartzCore','-framework','WebKit','-framework','QuickLook',
         '-Xlinker','-install_name','-Xlinker','@rpath/StreamsideNativeProof.framework/StreamsideNativeProof',
         '-Xlinker','-rpath','-Xlinker','/usr/lib/swift','-Xlinker','-dead_strip'], label='Link native interoperability and SwiftUI framework')
    run(['codesign','--force','--sign','-','--timestamp=none',binary])
    run(['codesign','--verify','--strict',binary], label='Verify ad-hoc component signature')
    run(['xcrun','swiftc','-O','native/swift/NativeModels.swift','native/swift/TwitchChatMessages.swift','native/swift/ChatRichText.swift','native/swift/ChatCatalogues.swift','native/swift/PlaybackDockLayout.swift','native/swift/LocalTestStream.swift','native/swift/StreamQualityPreferences.swift','native/swift/MarkedContentGate.swift','tests/native_frontend/swift/RenderedFrameDirection.swift','tests/native_frontend/swift/ModelsTests.swift','-o','output/models-tests']+development)
    info['model_tests']=run([str(output/'models-tests')], label='Test account, feed, repeated render direction and presentation models')
    if 'PASS: mini-player dock geometry' not in info['model_tests']:
        raise ValueError('Mini-player geometry validation missing')
    if 'PASS: Twitch emote ranges' not in info['model_tests'] or 'PASS: Twitch chat badges and third-party emote catalogues' not in info['model_tests']:
        raise ValueError('Rich chat parser and catalogue validation missing')
    if 'PASS: read-only chat parsing' not in info['model_tests']:
        raise ValueError('Read-only chat parser validation missing')
    if 'PASS: bounded burst delivery' not in info['model_tests'] or 'PASS: theatre zoom focal geometry' not in info['model_tests']:
        raise ValueError('Chat burst delivery or theatre zoom model validation missing')
    if 'PASS: per-channel quality persistence' not in info['model_tests']:
        raise ValueError('Per-channel quality/account avatar model evidence missing')
    if 'PASS: local test data' not in info['model_tests']:
        raise ValueError('Local test data and development isolation regression missing')
    if 'PASS: marked thumbnail preference' not in info['model_tests']:
        raise ValueError('Existing thumbnail preference regression evidence missing')
    if 'PASS: duplicate render direction' not in info['model_tests']:
        raise ValueError('Repeated render direction regression evidence missing')
    run(['xcrun','clang','-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror','-Inative','-Inative/shared','-Igenerated',
         'native/SSNAdBlock.m','tests/native_frontend/adblock_test.m','-framework','Foundation','-o','output/adblock-tests'], label='Build shared VAFT and native transport fixture')
    for selection in ['baseline','native']:
        run([str(output/'adblock-tests'),selection],label='Test VAFT '+selection+' token routing, manifests, cancellation and preference')
    run(['xcrun','clang','-fblocks','-Wall','-Wextra','-Werror','-Inative',
         'native/SSNContentLabels.m','tests/native_frontend/content_labels_test.m','-framework','Foundation','-o','output/content-labels-tests'], label='Build native content-label request lifetime fixture')
    observed=run([str(output/'content-labels-tests')], label='Test content-label metadata result, cancellation and native account boundaries')
    if not observed.startswith('CONTENT_LABELS PASS:') or 'PASS: marked consent' not in info['model_tests']:
        raise ValueError('Marked-content validation evidence missing')
    run(['xcrun','swiftc','-O','-swift-version','5','-warnings-as-errors',
         'native/swift/NativeModels.swift','native/swift/LocalTestStream.swift','native/swift/StreamQualityPreferences.swift','native/swift/MarkedContentGate.swift','native/swift/TheatrePlayback.swift','native/swift/TwitchChatMessages.swift','native/swift/ChatRichText.swift','native/swift/ChatCatalogues.swift','native/swift/PlaybackDockLayout.swift','native/swift/PlaybackPresentation.swift',
         'tests/native_frontend/swift/PlaybackAdmissionTests.swift','-o','output/admission-tests']+development, label='Build shared inline preview/player consent ownership tests')
    admission=run([str(output/'admission-tests')], label='Test deferred media, pending Watch, thumbnail choice and cancellation')
    if not admission.startswith('INLINE_ADMISSION PASS:') or 'MINI_PLAYER_OWNERSHIP PASS:' not in admission or 'CHAT_HISTORY PASS:' not in admission:
        raise ValueError('Inline playback admission evidence missing')
    run(['xcrun','clang','-fblocks','-Wall','-Wextra','-Werror','-Inative',
         'native/SSNProfile.m','tests/native_frontend/profile_test.m','-framework','Foundation','-o','output/profile-tests'], label='Build native profile normalization and account lifetime fixture')
    profile_native=run([str(output/'profile-tests')], label='Test profile privacy filtering, account change, cancellation and errors')
    run(['xcrun','swiftc','-O','-swift-version','5','-warnings-as-errors',
         'native/swift/NativeModels.swift','native/swift/LocalTestStream.swift','native/swift/ChannelProfileModel.swift','native/swift/PanelMarkdown.swift',
         'tests/native_frontend/swift/ProfileTests.swift','-o','output/profile-model-tests']+development,
         label='Build profile data and follow/notification state tests')
    profile_model=run([str(output/'profile-model-tests')], label='Test profile decoding, panels, mutations, verification and account loss')
    if not profile_native.startswith('PROFILE_NATIVE PASS:') or not profile_model.startswith('PROFILE_MODEL PASS:'):
        raise ValueError('Profile validation evidence missing')
    info['profile_tests']=dict(native=True,model=True)
    info['marked_content_tests']=dict(passed=True,consent=True,preferences=True,cancellation=True,native_request=True,inline_admission=True,mini_player_ownership=True)
    info['adblock_tests']={k:True for k in ['passed','default_enabled','disabled_passthrough','baseline_untouched','native_tokens','clean_alternate','fallback_segments','stream_isolation','cancellation','account_change','preference_restoration']}
    info['uikit_ownership_tests']=test_window_ownership(root, output, config, run)
    info['codesign']='ad-hoc; IPA still requires device-authorized re-signing'
    (output/'compiler.json').write_text(json.dumps(info,indent=2)+'\n')
    print(f'PASS: {mode_name} compiled, linked and all required receipts verified', flush=True)


def test_window_ownership(root, output, config, run):
    from simulator_environment import isolated_pasteboard
    with isolated_pasteboard(run):
        return run_window_ownership(root, output, config, run)


def run_window_ownership(root, output, config, run):
    """Run the production window hook with real UIKit; no donor or account."""
    simulator_sdk=run(['xcrun','--sdk','iphonesimulator','--show-sdk-path'])
    architecture='arm64' if platform.machine()=='arm64' else 'x86_64'
    stage=root/'ownership-simulator';stage.mkdir()
    # Isolate the production setter from the donor integration. This is the
    # exact owned Objective-C class selector used by the compiled Swift host.
    (stage/'SSNSwiftUI-Swift.h').write_text(
        '#import <UIKit/UIKit.h>\n@interface SSNSwiftUIHost : NSObject\n'
        '+ (void)retainAuthenticationRoot:(UIViewController *)root;\n@end\n')
    bundle=stage/'OwnershipTest.app';bundle.mkdir()
    bundle_id='dev.streamside.ownershiptest'
    (bundle/'Info.plist').write_bytes(plistlib.dumps(dict(
        CFBundleIdentifier=bundle_id,CFBundleExecutable='OwnershipTest',
        CFBundleName='OwnershipTest',CFBundlePackageType='APPL',CFBundleVersion='1',
        CFBundleShortVersionString='1.0',MinimumOSVersion='16.4',
        LSRequiresIPhoneOS=True,UIDeviceFamily=[1,2],UILaunchScreen={})))
    run(['xcrun','clang','-target',architecture+'-apple-ios16.4-simulator','-isysroot',simulator_sdk,
         '-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror','-DSSN_NATIVE='+str(int(config['mode']=='native')),
         '-Inative','-Igenerated','-I'+str(stage),
         'native/SSNLaunch.c','native/SSNWindowOwnership.m','tests/native_frontend/ownership_test.m',
         '-framework','UIKit','-framework','Foundation','-o',str(bundle/'OwnershipTest')])
    run(['codesign','--force','--sign','-','--timestamp=none',str(bundle)])
    clock_bundle=stage/'ClockTest.app';clock_bundle.mkdir()
    clock_id='dev.streamside.clocktest'
    clock_plist=plistlib.loads((bundle/'Info.plist').read_bytes())
    clock_plist.update(CFBundleIdentifier=clock_id,CFBundleExecutable='ClockTest',CFBundleName='ClockTest')
    (clock_bundle/'Info.plist').write_bytes(plistlib.dumps(clock_plist))
    run(['xcrun','swiftc','-target',architecture+'-apple-ios16.4-simulator','-sdk',simulator_sdk,
         '-swift-version','5','-warnings-as-errors','-parse-as-library',
         'native/swift/StreamClock.swift','native/swift/MeasuredStreamTitle.swift','native/swift/TitleHaptics.swift',
         'tests/native_frontend/swift/ClockTests.swift','-framework','CoreHaptics','-framework','AVFAudio',
         '-o',str(clock_bundle/'ClockTest')])
    run(['codesign','--force','--sign','-','--timestamp=none',str(clock_bundle)])
    preview_bundle=stage/'QuickLookTest.app';preview_bundle.mkdir()
    preview_id='dev.streamside.quicklooktest'
    preview_plist=dict(clock_plist,CFBundleIdentifier=preview_id,CFBundleExecutable='QuickLookTest',CFBundleName='QuickLookTest')
    (preview_bundle/'Info.plist').write_bytes(plistlib.dumps(preview_plist))
    run(['xcrun','swiftc','-target',architecture+'-apple-ios16.4-simulator','-sdk',simulator_sdk,
         '-swift-version','5','-warnings-as-errors','-parse-as-library',
         'native/swift/AnchoredPreviewController.swift','native/swift/QuickLookController.swift','native/swift/ThumbnailActions.swift','native/swift/ContextPreviewSession.swift',
         'native/swift/StreamTags.swift','native/swift/NativeModels.swift','native/swift/LocalTestStream.swift',
         'tests/native_frontend/swift/QuickLookTests.swift','-o',str(preview_bundle/'QuickLookTest')],
         label='Build anchored-preview ownership and source-target tests')
    run(['codesign','--force','--sign','-','--timestamp=none',str(preview_bundle)])
    playback_bundle=stage/'PlaybackTest.app';playback_bundle.mkdir()
    playback_id='dev.streamside.playbacktest'
    (playback_bundle/'Info.plist').write_bytes(plistlib.dumps(dict(CFBundleExecutable='PlaybackTest',CFBundleIdentifier=playback_id,
        CFBundleName='PlaybackTest',CFBundleVersion='1',CFBundlePackageType='APPL',LSRequiresIPhoneOS=True,UILaunchScreen={})))
    run(['xcrun','clang','-target',architecture+'-apple-ios16.4-simulator','-isysroot',simulator_sdk,
         '-fblocks','-Wall','-Wextra','-Werror','-DSSN_NATIVE=1','-Inative','-Igenerated',
         'native/SSNPlayback.m','tests/native_frontend/playback_test.m','-framework','UIKit','-framework','Foundation',
         '-framework','AVFAudio','-framework','AVKit','-framework','CoreMedia','-framework','CoreVideo','-framework','CoreImage','-framework','CoreGraphics','-framework','QuartzCore','-o',str(playback_bundle/'PlaybackTest')])
    run(['codesign','--force','--sign','-','--timestamp=none',str(playback_bundle)])
    launch_bundle=stage/'LaunchTest.app';launch_bundle.mkdir()
    launch_id='dev.streamside.launchtest'
    launch_plist=plistlib.loads((bundle/'Info.plist').read_bytes())
    launch_plist.update(CFBundleIdentifier=launch_id,CFBundleExecutable='LaunchTest',CFBundleName='LaunchTest')
    (launch_bundle/'Info.plist').write_bytes(plistlib.dumps(launch_plist))
    run(['xcrun','clang','-target',architecture+'-apple-ios16.4-simulator','-isysroot',simulator_sdk,
         '-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror','-DSSN_NATIVE=1','-DSSN_DEV_LAUNCH_SELECTOR=1',
         '-Inative','-Igenerated','-I'+str(stage),'native/SSNLaunch.c','native/SSNLaunchPreferences.m',
         'native/SSNWindowOwnership.m','tests/native_frontend/launch_test.m',
         '-framework','UIKit','-framework','Foundation','-o',str(launch_bundle/'LaunchTest')])
    run(['codesign','--force','--sign','-','--timestamp=none',str(launch_bundle)])
    runtimes=json.loads(run(['xcrun','simctl','list','runtimes','--json']))['runtimes']
    runtime=next(r['identifier'] for r in runtimes if r.get('isAvailable') and r['identifier'].startswith('com.apple.CoreSimulator.SimRuntime.iOS-'))
    types=json.loads(run(['xcrun','simctl','list','devicetypes','--json']))['devicetypes']
    device_type=next(t['identifier'] for t in types if t['name'].startswith('iPhone 17 Pro'))
    device=run(['xcrun','simctl','create','Streamside ownership test',device_type,runtime])
    try:
        run(['xcrun','simctl','boot',device])
        run(['xcrun','simctl','bootstatus',device,'-b'], label='Boot iPhone simulator and wait for readiness')
        run(['xcrun','simctl','install',device,str(bundle)])
        run(['xcrun','simctl','launch','--console',device,bundle_id], label='Test native window and navigation ownership')
        container=Path(run(['xcrun','simctl','get_app_container',device,bundle_id,'data']))
        receipt=json.loads((container/'Documents/ownership-test.json').read_text())
        if receipt != dict(passed=True,native=config['mode']=='native',blocked=2 if config['mode']=='native' else 0,failures=0):
            raise ValueError('UIKit ownership test failed: '+str(receipt))
        run(['xcrun','simctl','install',device,str(clock_bundle)])
        run(['xcrun','simctl','launch','--console',device,clock_id], label='Test clock, full-title measurement and haptics')
        clock_container=Path(run(['xcrun','simctl','get_app_container',device,clock_id,'data']))
        observed=json.loads((clock_container/'Documents/clock-test.json').read_text())
        if observed != dict(passed=True,ticking=True,paused=True,resumed=True,title_measurement=True,haptic_pattern=True):
            raise ValueError('UIKit clock/title interaction test failed: '+str(observed))
        clock_receipt={k:observed[k] for k in ['passed','ticking','paused','resumed']}
        interactions={k:observed[k] for k in ['title_measurement','haptic_pattern']}
        run(['xcrun','simctl','install',device,str(preview_bundle)])
        run(['xcrun','simctl','launch','--console',device,preview_id], label='Test source targeting, all-tag wrapping, ordered handoff and lifecycle cancellation')
        preview_container=Path(run(['xcrun','simctl','get_app_container',device,preview_id,'data']))
        quicklook=json.loads((preview_container/'Documents/quicklook-test.json').read_text())
        expected_quicklook=dict(passed=True,failures=[],source_target=True,hold_cancellation=True,unblocked_return=True,dismiss_before_handoff=True,single_handoff=True,teardown=True,all_tags_wrap=True,lifecycle_cancellation=True,consent_before_preview=True,action_press_feedback=True)
        if quicklook!=expected_quicklook:raise ValueError('Native Quick Look lifecycle failed: '+str(quicklook))
        run(['xcrun','simctl','install',device,str(playback_bundle)])
        run(['xcrun','simctl','launch','--console',device,playback_id], label='Test cold and concurrent preview audio, adaptive preview budgets, same-player takeover, responsive retirement, ordered restoration and playback lifecycle')
        playback_container=Path(run(['xcrun','simctl','get_app_container',device,playback_id,'data']))
        playback=json.loads((playback_container/'Documents/playback-test.json').read_text())
        expected_playback={k:True for k in ['passed','background_resume','picture_in_picture_handoff','account_stop','cancellation','teardown','source_encoding','playing_observed','local_pause_resume','paused_frame','stream_only_mute','control_intent_retained','preview_muted_before_load','preview_mixes_audio','theatre_audio_promotion','preview_cold_audio','async_retirement','audio_preparation_cancellation','audio_retirement_ordering','vaft_lifetime','pending_consent_promotion','quality_selection','quality_restoration','quality_teardown','latency_policy','latency_sampling','concurrent_preview_audio','concurrent_preview_quality','concurrent_preview_takeover']}
        if playback!=expected_playback:raise ValueError('Synthetic UIKit playback lifecycle failed: '+str(playback))
        run(['xcrun','simctl','install',device,str(launch_bundle)])
        for index in range(3):
            run(['xcrun','simctl','launch','--console',device,launch_id], label=f'Test one-shot frontend selection: process {index + 1}/3')
        launch_container=Path(run(['xcrun','simctl','get_app_container',device,launch_id,'data']))
        launches=json.loads((launch_container/'Documents/launch-test.json').read_text())
        expected_launches=[dict(stage=i,passed=True,native=i!=1,pending=i==0,origin=2 if i==1 else 1) for i in range(3)]
        if launches!=expected_launches:raise ValueError('Three-process launch selection failed: '+str(launches))
        controls_ui=None
        if config['mode']=='native':
            from controls_ui import run_controls_ui
            controls_ui=run_controls_ui(root,stage,device,run)
        return dict(quicklook_receipt=quicklook,controls_ui_receipt=controls_ui,launch_receipt=launches,playback_receipt=playback,title_interaction_receipt=interactions,clock_receipt=clock_receipt,result='PASS',environment='iOS Simulator; real UIKit, synthetic owned controllers, no donor',receipt=receipt)
    finally:
        run(['xcrun','simctl','shutdown',device])
        run(['xcrun','simctl','delete',device])


if __name__=='__main__':main()
