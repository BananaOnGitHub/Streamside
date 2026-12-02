# Portrait native playback trial

Work began from clean `feat/native-frontend` at `b87d458ad69a2cf0068b5512e5eba86be0d85866`.
The preceding endpoint-feedback fix is device-confirmed by the user; its custom
thumb lost Liquid Glass styling. Earlier records and package identities remain
in [the slider trial](SWIFTUI_CYCLE_SLIDER_FIX.md). This trial adds the first
Streamside theatre; earlier no-runtime results do not establish playback isolation.

## Implementation

[CycleSlider](../../native/swift/CycleSlider.swift) retains its own seven-stop
selection and feedback gating. Its thumb now uses the public iOS 26
`glassEffect(.regular.interactive(), in: Circle())`; earlier iOS and Reduce
Transparency retain the opaque fallback. This changes appearance without restoring
the system stepped slider's automatic feedback. Reduce Motion still disables the
cycle control and preserves its saved choice. Apple's
[interactive glass API](https://developer.apple.com/documentation/swiftui/glass/interactive(_:))
is the visual interaction boundary; physical appearance/feedback require a device.

A live row opens [NativeTheatre](../../native/swift/NativeTheatre.swift) through
the existing guarded [SwiftUIHost](../../native/swift/SwiftUIHost.swift). The actual
presented UIKit hosting controller supports portrait and requests portrait scene
geometry. A 16:9 native player surface sits at the top, status/title below it, with
space reserved for future chat. Close and Diagnostics remain accessible. Restricted
rows are refused with an explanation: this trial does not implement Twitch's
content-consent gates. No chat, mini-player or PiP is constructed.

The dedicated [request adapter](../../native/SSNPlaybackRequest.c) uses the existing
`TKGraphQL.sharedInstance.apolloClient`, the donor's generated
`PlaybackAccessTokenParams` / `StreamAccessTokenQuery`, and native
`TWApolloClient.fetchAsPromise(query:cachePolicy:)`. The existing HTTP authorization,
client-integrity and Apollo response/error machinery remain in the request path.
No account OAuth value/header is read or copied. Requests require the same opaque
native authorization object that supplied the verified account, and no monitoring
failure. The query explicitly uses platform `ios` and interactive player type
`site`, with the nullable arguments matching the inspected native live request.
Its validity for device entitlement is pending an actual request.

This is reuse of the native query/client, **not** a claim to have reused the private
`StandardMediaPlaybackSourceRequester` or its cache. Those newer requesters use
private Swift async/generic boundaries. The facade constructs the Usher HLS URL
with NSURLComponents and the returned short-lived media grant; IVS loads its
manifest/segments and enforces the signed policy. Neither the grant nor URL crosses
into SwiftUI, diagnostics or persistence. Failed/absent native responses stop the
attempt. There is no public-endpoint fallback, credential extraction, independent
account renewal, or invented account-token refresh policy. Authorization failures,
restrictions, regional/network failures and eventual media-grant expiration remain
device validation cases; no policy or consent gate is bypassed as a workaround.

[SSNPlayback](../../native/SSNPlayback.m) owns the bundled `IVSPlayer` and
`IVSPlayerView`, without embedding another SDK. Typed Objective-C messages follow
exact donor method encodings checked at packaging and again before creation.
Every player operation runs on the main thread. A 250 ms owned poll observes native
promise completion, IVS state/error and decoded-frame presence; requests/loading/
stalls have 30-second timeouts. Playing and decoded-frame observations are distinct.
The facade installs a playback/movie audio session, then restores the prior
category/mode/options on release if they still match its own configuration.
No donor error is stringified because errors can contain credential-bearing URLs.

Leaving cancels pending work, pauses the player, detaches the view, releases its
references and restores owned audio configuration. Resigning active does the same;
becoming active requests a fresh media grant. Account loss/authorization-object
change immediately stops playback. This first iteration deliberately does not keep
background audio. The account manager, login coordinator, restoration notifications,
scene delegate and root-ownership guard remain in place.

## Exact donor and ABI evidence

The only admitted input is Twitch **32.0**, build **263110145453907615**, IPA SHA-256
`076d8cced98bfce0baeaf4cc6e71adf0eedd8110f4430db501a1e39225839129`.
[The admission plan](../../native/twitch32.json) additionally pins TwitchGraphQLAPI,
ApolloAPI and AmazonIVSPlayer image identities. The bundled IVS framework identifies
itself as version 1.58.0, bundle version 1. Existing RN/Hermes patch/probe
entries are unchanged: 25 probes across four armed images, with the same native
fail-before-runtime behavior and matching-proof positive-control requirement.

Selected inspected boundaries (unslid addresses, exact input only):

| Boundary | Image/address | Concrete lowering |
| --- | --- | --- |
| Existing live requester | Twitch `0x1025e0810`–`0x1025e0958` | Nullable inputs, `ios`, native token query and native Apollo execution |
| `apolloClient` getter | TwitchKit `0x2cda90` | Graph self X20; retained two-word client X0/X1 |
| Playback params constructor | TwitchGraphQLAPI `0x75644c` | X0–X7 plus seven stack slots; one-word InputDict result |
| Token query constructor | TwitchGraphQLAPI `0x3ef144` | Name X0/X1, params X2, metatype X20; allocated query X0 |
| Simple fetch-as-promise overload | TwitchKit `0x24d7d4` | Query X0, cache tag W1, client X2/X3, query metadata X4, conformance X5, result X8 |
| Native generated token selection | Twitch `0x100c4614c` | Loads Data's direct word into X0 before exported token getter |
| Optional token getter | TwitchGraphQLAPI `0x5b29d4` | Direct Data word X0; optional token word X0 |
| Signature/value getters | TwitchGraphQLAPI `0x161764` / `0x1433a0` | Direct token word X0; native Swift String X0/X1 |
| IVS init/load/play/pause | AmazonIVSPlayer `0x60ce0` / `0x626c4` / `0x62710` / `0x626cc` | Objective-C encodings recorded in the plan |

Storage sizes, optional tag handling, destruction and Promise generic metadata come
from the runtime's metadata/value witnesses. GraphQLQuery conformance comes from
`swift_conformsToProtocol`; no protocol witness slot is guessed. Runtime admission
requires one-word generated values/promises and two-word Swift String. The adapter
uses 51 admitted Swift function entries total and 11 admitted Objective-C service
entries including the existing logout adapter. Packaging rechecks exports, addresses,
prefixes, Objective-C encodings and whole-image identities.

AWS documents the public
[player/view, main-thread use and background pause](https://docs.aws.amazon.com/ivs/latest/LowLatencyUserGuide/ios-getting-started.html)
and [state values](https://aws.github.io/amazon-ivs-player-docs/1.32.0/ios/Enums/IVSPlayerState.html).
Documentation establishes API semantics; the bundled donor establishes actual
available methods/encodings. No current upstream player framework is downloaded.

## Diagnostics and validation boundaries

Exports add bounded numeric `playback_phase`, `playback_error`, `playback_last_error` and nine cumulative
`playback_events`, ordered: opened, native request, player created, playing first
observed, decoded frames first observed, adapter player release, failure,
resigned-active teardown, closed. Each new source request can record another playing/
decoding transition. The release event proves an adapter release call, not SDK
object deallocation or a measured absence of leaks. The last nonzero error survives closing/retrying within the process; earlier
launch reports retain their own recorded states. Counters never contain channel
names, titles, URLs, grants, credentials or native error descriptions. The interface
also shows playback phase/error and created/release counts in Diagnostics.

Phases: 0 stopped, 1 requesting, 2 loading, 3 playing, 4 buffering, 5 inactive,
6 ended, 7 failed. Error categories: 1 session/monitor/navigation unavailable,
2 player ABI, 3 request ABI/input unavailable, 4 native entitlement request failure,
5 audio configuration, 6 timeout, 7 IVS error. A playing flag alone does not prove
visible video/audio or zero JavaScript activity.

The Apple workflow compiles and links both modes, executes existing model/ownership/
clock/title tests, and a new synthetic UIKit playback fixture using production
SSNPlayback with owned fake IVS/GraphQL objects. It checks source percent-encoding,
playing observation, pending cancellation, teardown, background/return and account
loss. Both component sets require the successful receipt. These tests do not execute
the donor or stream real video/audio. Local native host tests pass 55/55,
including 17 compiled ARM64 register-boundary tests and rejection of missing playback
validation and preservation of playback failures after closing. Apple build/package results are recorded separately below when available.

## Device check

1. Sign/install the matching **baseline** with Feather using the established app/keychain
   identity. Exercise Twitch until the baseline reports positive RN/Hermes observations,
   then export the baseline report. Replace it with the matching **native** IPA.
2. Open Settings and check the cycle thumb looks glassy. Hold/jitter both slider ends;
   feedback should occur only when selecting another cycle. Check Reduce Motion too.
3. Tap a live unrestricted followed channel. Confirm portrait theatre, moving video,
   sound and no rotation to landscape. Wait at least 30 seconds and export a report
   from the theatre's Diagnostics button while playback is working (or failing).
4. Close the stream. Confirm audio stops and the followed list remains. Open another
   stream; background/return, then close and export again. Close/reopen the app and
   confirm the account/feed still restore. Recheck logout/login when practical.
5. Send the exports and describe video/audio, teardown and rotation results. Reports
   must show matching calibration, armed mask 15, no monitoring failures and zero
   guarded runtime entries across playback. A blocked runtime attempt/failure must be
   retained and investigated; do not silently permit JavaScript to make playback work.

Actual authenticated stream access, playback, audio, portrait behavior, device
teardown/leaks and RN/Hermes isolation remain **unverified until physical-device
results**. Current Apple compilation/package status is not device acceptance.

## Initial Apple validation failure

The first published implementation was `987b6ff`; its Apple run
[43337102864](https://github.com/BananaOnGitHub/Streamside/actions/runs/43337102864)
was superseded/cancelled after explicit theatre actor isolation and fixture C-bool
corrections in `80b621e`. Linux runs for both revisions passed.

[Apple run 43337348795](https://github.com/BananaOnGitHub/Streamside/actions/runs/43337348795)
for `80b621eb1e9a29092e6566ae5dcbfee75dab0199` failed its baseline component's synthetic
playback lifecycle fixture after successful Swift/Objective-C compilation, linking,
signature verification, models, UIKit ownership and clock/title fixtures. The
receipt was `playing_observed=false`, `passed=false`, with background/return,
account stop, cancellation, teardown and source encoding true. No distributable
components or IPA were admitted from that run. The failure logs are retained
outside the source checkout under `artifacts/ci/failure-80b621e…`.

The fixture initially sampled its first playing/decoding state after a fixed 1.1 s.
The correction waits up to 10 s for the actual required playing **and** decoded-frame
observations, fails immediately on player failure, and captures numeric initial
state on failure. It keeps every lifecycle assertion and does not treat missing
observations as success. The delay hypothesis needs the corrected run; the initial
failure is not reclassified as a pass. The production 30 s timeouts are unchanged.
The refinement also stops media synchronously on Close and preserves the last
nonzero playback error after closing/retrying, tested by the host diagnostic core.

A pre-package static audit of `7138847` found four generated query/params metadata
accessors missing from the admission table. The facade would have failed closed
with request-ABI error 3 before making a request. They are now admitted from exact
exports/prefixes, raising the total from 47 to 51. A host test requires literal
native metadata/function dependencies across the integration/account/feed/playback
adapters to be present in the admission plan. This fixes a validation-coverage gap;
the synthetic player fixture replaces the request boundary and cannot establish
actual donor metadata/service availability. No IPA was packaged or delivered from
the incomplete plan.

[Corrected Apple run 43338741179](https://github.com/BananaOnGitHub/Streamside/actions/runs/43338741179)
for `7138847b37edacd17bdd3e82d07568bca26ebf3e` passed both compiled modes, all
synthetic UIKit playback lifecycle observations, model/ownership/clock/title checks,
17 Apple-compiled ABI tests, component admission 10, core 9, Foundation 1 and
comparison 5. This supports the fixture timing correction. Its incomplete donor
metadata plan remains superseded; no IPA was made from its components. The full
corrected metadata source receives another source-matched build before packaging.

## Validated source and diagnostic packages

Final compiled/packaged source: `2bbfb860e46ac066f83fca870db57370084e730c`.
[Artifact receipts](SWIFTUI_NATIVE_PLAYBACK_ARTIFACTS.json) contain exact source,
proof, donor/build, toolchain, test results, framework/modified-image hashes,
independently recomputed IPA hashes and retained workflow/failure-log hashes.

[Apple Actions 43340009333](https://github.com/BananaOnGitHub/Streamside/actions/runs/43340009333)
passed with pinned Xcode 26.6 / 17F113, Swift 6.3.3 and iPhoneOS SDK 26.5. Both
frameworks compiled/linked and passed ad-hoc signature verification. Both model
programs, real UIKit ownership/clock/title fixtures and the synthetic playback
fixture passed. All seven playback receipt fields are true, including playing/
decoding observation, background/return, account stop, cancellation, teardown and
source encoding. ABI 17, component admission 10, core 9, Foundation 1 and comparison
5 checks passed. Local native host tests passed 55/55. The corrected fixture now
observes the required state; its earlier failed result remains preserved above.

[Linux Actions 43340009221](https://github.com/BananaOnGitHub/Streamside/actions/runs/43340009221)
passed: 224 tests, 220 passed, four existing Apple/donor/Hermes-runner skips.
Documentation validation passed. Local assembly re-admitted the exact donor,
51 Swift boundaries, 11 Objective-C service entries and unchanged 25 runtime probes,
verified every retained donor entry and original HBC, and checked ZIP integrity.
Independent hashing verified both IPAs, modified images, owned frameworks and the
unchanged bundled IVS binary. IPAs remain under the external artifacts directory
and require Feather signing with the same application/keychain identity.
No donor, IPA, certificate or private key was uploaded to Actions.

Static follow-up also confirmed all four generated query/params metadata headers
use imported object/bridge-object value witnesses (`BoWV`/`BbWV`), consistent with
the runtime-checked one-word lowering. ApolloAPI exports the GraphQLQuery protocol;
both Twitch and TwitchKit import the exact Foundation NSString-to-Swift-String
bridge used by the facade. These are ABI/static observations, not network execution.

Reproduction from this source or a proof-compatible documentation-only descendant,
using empty external output locations:

```sh
gh run download 43340009333 --name swiftui-components-2bbfb860e46ac066f83fca870db57370084e730c --dir ../artifacts/ci/2bbfb860e46ac066f83fca870db57370084e730c
python3 tools/native_frontend/components.py verify --output ../artifacts/ci/2bbfb860e46ac066f83fca870db57370084e730c
python3 tools/native_frontend/build.py --donor ../donors/tv.twitch-32.0.ipa --frontend swiftui --components ../artifacts/ci/2bbfb860e46ac066f83fca870db57370084e730c --mode both --output ../artifacts/native-frontend/swiftui/playback-rebuild
```

After component retention expires, rebuild the pinned source workflow. A replacement
assembly has its own hashes; earlier receipts must retain their original identities.
This completes an installable diagnostic candidate after local signing, **not**
physical-device playback acceptance. Authenticated entitlement, visible video/audio,
portrait behavior, actual SDK teardown/performance and zero RN/Hermes throughout
playback still require the device sequence above. Stop at that validation milestone.


## Twitch 32.2 playback latency investigation

The exact 32.2 donor contains Amazon IVS Player 1.59.0 (framework bundle build 1). Twitch's RN-facing native `TwitchIVSPlayerView` has a `lowLatency` property initialized to true, with both initial-buffer override values initialized to zero. Its native property setter and source setup dispatch to IVS's public `setLiveLowLatencyEnabled:`; its buffer helper applies a positive low-latency override using millisecond-scale CMTime when requested. The wrapper also configures network recovery and reads IVS's actual low-latency and live-latency properties. The static defaults do not establish remote configuration, per-stream overrides or realized delay on a device.

Streamside previously let IVS use its inherent settings. The [IVS iOS SDK API reference](https://aws.github.io/amazon-ivs-player-docs/1.56.0/ios/Classes/IVSPlayer.html) documents low latency as enabled by default for compatible streams; the default initial buffer is one second in that mode (two seconds in normal mode). Reducing the initial buffer can worsen stalls and affects startup, not necessarily steady-state delay. `setRebufferToLive:` allows the SDK to recover at the live edge after a stall instead of retaining accumulated delay, at the cost of potentially skipping content. Leave initial buffer duration, network recovery, playback rate, quality selection and the existing source/authorization path unchanged for this experiment.

The native Player settings now include a default-on Low latency preference. Each fresh IVS player reads it before load, enabling both low-latency mode and live-edge rebuffer recovery when on, disabling both when off. A preview-to-theatre promotion reuses the same configured player; no extra load or audio activation is introduced. The five additional Objective-C selectors and their actual signatures are pinned in the 32.2 donor plan. Runtime signatures are checked before invocation; an unavailable boundary leaves SDK defaults in place and records the unsupported configuration. No RN host or new donor hook is introduced.

For device measurement, the adapter samples actual low-latency mode, server-to-player delay and remaining buffered video every two seconds of decoded, unpaused theatre playback. Preview playback and paused/unobserved values are excluded; numeric durations outside 0–120 seconds are rejected. Reports add fixed-size, native-only fields:

- `playback_latency_config`: player configurations [normal, low latency, unsupported] (including previews).
- `playback_rebuffers`: post-playing buffering transitions in theatre [normal, low latency].
- `playback_latency_samples`: two rows [normal, low latency]; each row contains [observations, effective low-latency observations, valid delay count, last delay ms, max delay ms, sum delay ms, valid buffered count, last buffered ms, max buffered ms, sum buffered ms]. A valid count of zero means unobserved, not zero latency. Calculate mean delay as sum divided by valid sample count.

The Apple fixture must verify both policies applied before load, fallback preference behavior on a new player, actual typed duration values and separate telemetry from each mode. Host tests verify numeric bounds, native/original isolation and donor-selector signatures. All 180 Ubuntu checks passed, including the new core telemetry and donor-selector tests. Apple compilation and simulator validation are pending. These are owned fixture/ABI checks, not measured streaming latency. On the iPhone, open the same live stream with Low latency enabled and disabled in separate sessions under similar Wi-Fi conditions, allow it to settle, then export native diagnostics. Compare effective mode, mean/last/max delay, buffer and rebuffer counts; repeat cellular if useful. Server-to-player delay is not full camera-to-screen or chat latency, so compare actual stream/chat responsiveness separately. Do not assert an improvement before physical evidence.


### Verified latency trial candidate

[Apple run 45896447879](https://github.com/BananaOnGitHub/Streamside/actions/runs/45896447879) passed for source `7f68b109896b1a929ee9cb34524a27e845dcb93b` with pinned Xcode 26.6 (17F113), iPhoneOS SDK 26.5. Both new playback receipts (`latency_policy`, `latency_sampling`) and all eight UI coordinate cases passed. The component archive SHA-256 is `c94ad363a99ce965195fab0f71e51ec105235a0e01c37ee170745ed6f8fa6b30`; Ubuntu verification passed.

The locally assembled and hash-verified native IPA is `artifacts/native-frontend/latency-7f68b10/StreamsideNativeProof-Twitch32-native.ipa` (196,650,562 bytes; SHA-256 `c9a55349aece816dc9edb56b127506ea00ba05935de0480658015c9d97eec76f`). The matching component manifest SHA-256 is `178c91b16f1cce2b8b84ed10a572309367aa277d552b6b611137d636329e0b53`, and the proof ID is `014e4aa63d4b14a59160f8fc81e4b6dd4b15e859f3614d3017c7216a49c40501`. The exact 32.2 donor is unchanged. No donor or final IPA was uploaded. Feather signing and actual latency/rebuffer measurements remain device work.


### First physical-device latency comparison (2026-11-27)

The supplied report is from the exact trial candidate; locally retained as `device-validation/native-latency-ab.json` (SHA-256 `bdaf38b2a8dc792c0038307ca6ff71d09143b2386af105fc533c6997510ede81`). Both requested modes configured successfully, with one player created for each, two playing/decoded-frame observations and two adapter releases. No playback errors, post-playing buffering transitions or guarded RN/Hermes/worklet entries were observed, and all three runtime images were armed. The holder count remained 1.

| Requested mode | Samples | Actual low-latency samples | Mean SDK-reported delay | Last delay | Maximum |
| --- | ---: | ---: | ---: | ---: | ---: |
| Normal | 45 | 0 | 4.909 s | 4.937 s | 4.945 s |
| Low latency | 19 | 0 | 5.606 s | 5.610 s | 5.644 s |

The preference reached the configuration path, but IVS did not report effective low-latency mode in either session. There is no observed improvement, and the low-latency recovery-on-rebuffer policy was not exercised because both rebuffer counters are zero. The SDK buffer field also grew to 98.005 s and 42.005 s respectively, unusually close to the session lengths; it cannot be interpreted as trustworthy remaining buffer depth from this evidence alone.

The current low-latency setting is retained. Further controlled testing should isolate playback transport and stream-side support before attempting buffer or rate changes: repeat with low latency requested and the optional playlist-processing feature disabled, using the same stream/network where possible. Compare active-mode samples and SDK-reported delay; the report does not by itself distinguish stream eligibility, playlist characteristics, remote configuration or SDK behavior. No transport or authorization changes are warranted on this evidence.


### Follow-up without optional playlist processing (2026-11-27)

A second export from the same process (launch 123) is stored locally as `device-validation/native-latency-direct.json`, SHA-256 `e585f9a010cb3c54fbb9abd4684fdf2a5f8407b2f3792d8477f1f97f4c9a26d7`. The optional playlist processing was disabled and its cumulative counters did not increase. Exactly one additional player configuration, creation, decoded playing observation and release occurred. The low-latency row added 63 valid delay observations and zero effective low-latency observations, with incremental mean 4.456 s and final delay 4.484 s. Normal-mode counters were unchanged; rebuffer and playback error counts remain zero.

This confirms effective low-latency mode was absent even without the optional playlist processing during this session. An ad break is not required for that comparison. The lower measured delay is a single uncontrolled session difference, not proof of causation. The reported buffer value again reached the 120 s validity ceiling, reinforcing the need to treat that field cautiously. All guarded runtime entries remain zero. The next useful physical check is a stream known to be in low-latency mode in the original client, with the same native preference enabled; this separates stream-side eligibility from client behavior. No source change was made.


### Cross-client comparison and media-delivery negotiation (2026-11-27)

A second anonymized channel was tested against the original RN theatre. In original UI the tester observed a chat message appear in the broadcast overlay after about 3–3.5 seconds; native theatre took at least 5 seconds. This is an informal end-to-end comparison, not a synchronized benchmark. The matching native report is preserved locally as `device-validation/native-latency-second-channel.json` (SHA-256 `6a4bc0865dc2a3328f101e44e13bee9b91571bd4fa8033ab4d848cf5aaa90692`). It records launch 124, one player in each requested latency mode, 51 requested-low observations averaging 5.066 s and 11 normal observations averaging 5.435 s. Effective low-latency observations were zero in both; no playback failures or rebuffering were recorded. The tester described enabling both optional playlist processing and low latency, then disabling both; the export's current optional-playlist preference is enabled, so its cumulative data cannot separately establish that preference for every session. All 24 guarded runtime counts remain zero.

Inspecting the pinned 32.2 HBC (version 98, SHA-256 `ec367e1b2c9fadeacc226a9911c387d6e2322dbcb78d60e6e93857fc234fda47`) offline shows that the original `VideoPlayerComponent` defaults to low latency enabled and no initial-buffer override; `VideoStatsOverlay` reads the native effective low-latency property. The original `buildUsherUrl` includes two media-delivery fields absent from Streamside's URL. The decoded object-literal shape 4756 in that exact function has `fast_bread` set to the string `true` and `player_backend` set to `mediaplayer`. Only these playback capability fields were inspected; no grant, request identity or account data was retained. The original SDK also supports the plain URL load path, so using a private player configuration object or invoking RN is not necessary for this trial.

The native URL builder now supplies the two same media-delivery capability fields for the actual IVS player, in both latency preference modes, leaving the local switch to IVS as in the original implementation. The existing source policy, native authorization, endpoint, quality and mute behavior, optional playlist processing, and player lifecycle are unchanged. The simulator fixture requires the exact six expected query items, including the unchanged synthetic grant encoding and both capability values, and repeats the check with the normal-latency preference. This is a specific candidate correction to the missing negotiation, not evidence that the server will enable low latency. Verify the actual low-latency samples and user-perceived overlay responsiveness on the next device build before tuning further.


### Delivery trial Apple validation attempt 1

[Run 45979369811](https://github.com/BananaOnGitHub/Streamside/actions/runs/45979369811) compiled and linked SwiftUI and passed the synthetic UIKit playback lifecycle/latency/source-encoding fixture. An unrelated coordinate case, `testChatCatchUp`, failed at the five-second XCTWaiter predicate asking whether a static text row was hittable after tapping the catch-up pill. The failure screenshot shows the pill dismissed, the new-messages divider and messages 61–63 visible, with the last row at the bottom of the transcript. The accompanying accessibility snapshot gives the transcript vertical interval 280–784 points, the final row 762–780 points and the marker 697.7–711 points. This evidence shows the catch-up behavior had occurred by the snapshot; it does not retroactively pass the failed assertion.

The coordinate test now verifies actual row geometry for display-only content: the next message must exist, have a nonempty frame contained by the transcript viewport and be within 24 points of its live edge. The visible marker must be contained in the viewport and precede the latest row. The subsequent automatic-follow check uses the same geometry requirement. The real off-center pill tap, dismissal, unread count, scroll preservation, keyboard, delivery and other UI assertions remain required. No production chat code, deadlines or gate receipts are changed. Bounded original failure evidence is retained locally with the build ticket, including `player-input-failure.zip` (SHA-256 `d616aee5c05b1c242f701a87eb3a2cf0d10ce253a34e221c1abce0941b10425a`); the new Apple validation is pending.


### Verified media-delivery trial candidate

[Run 46050606043](https://github.com/BananaOnGitHub/Streamside/actions/runs/46050606043) succeeded at source `72d6081e781259cf928505686807148b916520d8` (Xcode 26.6/17F113, iPhoneOS SDK 26.5). All eight simulator coordinate cases, including the corrected chat visibility gate, and the playback source-encoding, latency policy and latency sampling fixtures passed. The verified component archive SHA-256 is `2bdc919e2894e35c0695eef726c84cc916f26dc10f3ab729d5866a25ec7a3216`, component manifest SHA-256 `00594e3b0a051badb428ea0382cbb8636620be3adc4ddf1a1c72bca55ce71a7c`.

Local native assembly from the exact 32.2 donor passed and the output hash was independently verified: `artifacts/native-frontend/latency-delivery-72d6081/StreamsideNativeProof-Twitch32-native.ipa`, 196,650,664 bytes, SHA-256 `746ca47de621e0853f4d2af62f2eebb1184b1aff69389507a8ed8a802d2ad0be`, proof ID `420351f2a292ec2437f059737e9fa334ad7a08563c547ecb76f67ec27080fd31`. Actual low-latency activation and responsiveness remain to be verified on device.


### Successful physical-device latency activation (2026-11-27)

The matching media-delivery candidate report is retained locally in `device-validation/native-latency-active.json` beside the IPA (SHA-256 `1d6c2c29c8e9bd4224abfb72db0efa73e4695805d820a4fbad1e0700a0b12103`). The tester confirmed noticeably improved responsiveness. All 43 observations requested low latency, all 43 reported that mode effective, and all 43 had valid measured delay. Mean server-to-player delay was 1.583 s, latest 2.395 s and maximum 2.448 s, compared with the previous separate trials' requested-low means of 5.066–5.606 s with no effective observations.

The report includes four native player configurations, four playing/decoded-frame observations, four releases and four closes, with zero recorded playback errors or post-playing rebuffers. The optional playlist-processing preference was enabled at export. All three runtime images were armed, all failure bits clear and all 24 guarded runtime entries zero. The holder entry remained one. This establishes actual low-latency activation for this observed workload and supports the delivery-negotiation correction. It does not establish universal stream eligibility, a controlled percentage latency reduction, behavior with the local toggle disabled in the corrected build, or a fresh matching original-startup calibration for the new proof. The buffer field remains unreliable as a measure of remaining buffer. No further code change is required for this successful check.

### Immediate visible pause across media transitions

Device feedback identified intermittent advancing frames after pressing Pause during media transitions. The previous facade sent one SDK pause and then ignored the SDK state while locally paused. The owned native facade now takes a single last-displayed frame via the documented [IVSPlayerLayer pixel-buffer API](https://aws.github.io/amazon-ivs-player-docs/1.49.0/ios/Classes/IVSPlayerLayer.html), calls pause, and presents an opaque, noninteractive aspect-fit still above the player surface. The two public selectors (`IVSPlayerView.playerLayer`, `IVSPlayerLayer.copyDisplayedPixelBuffer`) were independently validated in the exact 32.2 IVS 1.59.0 binary and are runtime signature-gated. [Core Image's eager rendering API](https://developer.apple.com/documentation/coreimage/cicontext/createcgimage%28_%3Afrom%3Aformat%3Acolorspace%3Adeferred%3A%29) produces an in-memory still limited to 1920px on its longest edge; a black shield is used when no displayed frame can be obtained. No frames are exported or captured continuously. The facade reasserts pause if the SDK returns to buffering or playing, including after quality synchronization. Resuming removes the shield, uses the same player and request, and restores the existing play behavior. Release/teardown removes all captured state. Playlist processing, authorization, latency policy, and mute preference are unchanged.

A required `paused_frame` simulator receipt uses a synthetic IVS layer with an actual Core Video buffer and verifies immediate shield installation, identity retention across simulated buffering/playing restarts, pause reassertion, no new request or player, removal on resume, and the no-frame fallback. This does not prove the timing or conversion on a physical iPhone with real IVS video; verify Pause during normal viewing and media transitions on-device.

[GitHub run 46199284416](https://github.com/BananaOnGitHub/Streamside/actions/runs/46199284416) for `06fbbec9146469823bb7a922f1bf25489733787d` compiled the SwiftUI device component and passed the rich-chat parser fixture, but the separate Objective-C simulator playback executable failed to link. Its new direct Core Graphics symbols and the synthetic `CALayer` subclass require explicit CoreGraphics and QuartzCore linkage, unlike the Swift-linked component's automatic dependencies. Both link commands now declare those frameworks. No simulator result or component admission is claimed for the failed run.

### Verified reserved-chat and immediate-pause test package

[GitHub run 46201289188](https://github.com/BananaOnGitHub/Streamside/actions/runs/46201289188) for `0f2ead5e0e7c5eeb78ca46bb39ad228ad0c37076` passed the Apple and ABI jobs, including the required `paused_frame` simulator receipt and the expanded rich-chat no-text-flash/no-reflow gate. All 182 local source/donor tests and 82 local component retrieval checks passed. Verified component archive SHA-256: `0499c8a143faf949e87866dc8d138c41ab71017cdd633c37eaf6a3bfec046de5`.

Local assembly from Twitch 32.2 build `263241857361451067` produced `artifacts/native-frontend/chat-reserved-pause-0f2ead5/StreamsideNativeProof-Twitch32-native.ipa`, 196,741,913 bytes, SHA-256 `fe02157622d604e10fe5a09c0d532cc5af8b5d50c0bda3ab606314c731c6f4e8`. Archive integrity passed. Real device frame capture/latency at Pause and live artwork delivery remain pending.

Physical-device review of the reserved-chat/immediate-pause package confirmed both changes worked.

## In-app mini-player and followed navigation dock

The previous full-screen theatre controller owned its playback facade and stopped it on disappearance. `PlaybackPresentation` now owns the authenticated stream in the persistent SwiftUI shell beneath the guarded UIKit root. Minimization and expansion change only presentation mode, preserving the exact facade, media view, native player, request, mute, pause and selected quality. A single `PassivePlayerSurface` stays mounted at a stable identity in `PlaybackDockScene`; its position, bounds and corner radius animate between theatre and dock. Theatre controls/info/chat remain view content; chat is retired while minimized and reconnects when theatre is restored. The original portrait theatre orientation policy is applied by the existing root navigation controller. The down arrow minimizes; a separate small in-app stop button retires the player. Account loss, closing a pending content warning or replacing a stream retires the same owner. Shared Quick Look/profile Watch still transfers the single existing facade; opening a different profile or committing to a Quick Look preview while docked retires the previous stream before the muted preview takes ownership, avoiding overlapping audio policies. An uncommitted/cancelled thumbnail hold does not retire playback.

The regular dock is a glass video panel above a two-item Followed/Search bar (Search intentionally disabled); user-driven scrolling collapses it into an aspect-preserving smaller video next to the selected heart. Upward scrolling or tapping the heart restores the regular dock. The geometry uses the native safe area, bounded player sizes and existing ABI-validated IVS `videoSize` (16:9 until valid dimensions arrive). The video itself remains unobscured and aspect-fit; only surrounding panels use glass, with a material or opaque Reduce Transparency fallback. Reduce Motion skips positional animation. The shell keeps the followed list mounted, reserving bottom inset so final rows remain reachable. Geometry updates are quantized and only state changes publish; refresh/layout changes do not trigger the collapse by themselves. The system [TabView bottom accessory](https://developer.apple.com/documentation/SwiftUI/TabViewBottomAccessoryPlacement) describes inline/expanded placement, but the video needs independently aspect-constrained height rather than a conventional compact music accessory. The owned dock uses native SwiftUI materials and a single moving UIKit surface. This is **in-app** minimization, not operating-system Picture in Picture; the existing app-inactive playback policy remains unchanged. No playback authorization, transport, RN instrumentation or donor hooks changed.

Validation extends the pure Swift geometry/scroll model, facade ownership/admission fixture and a ninth coordinate case using the production dock/scroll view plus a synthetic UIKit media surface. The latter checks actual surface-container identity, repeated minimize/expand, 4:3 native dimensions, scroll-driven compact layout, both tap targets, selected-tab expansion, disabled Search and explicit stop. Apple compilation, real IVS render continuity, actual transition appearance and device lifecycle remain pending.

[GitHub run 46222938244](https://github.com/BananaOnGitHub/Streamside/actions/runs/46222938244) for `69632c4fba99c92ce0b8b1c8f70804bfec5139df` failed before simulator execution. The shell's safe-area inset retained a stray closing parenthesis from its earlier wrapper, and the root navigation controller accessed `super.shouldAutorotate`, deprecated on iOS 16 and rejected by the pinned warning-as-error configuration. The correction removes both errors; portrait theatre still uses the supported interface orientation mask, preferred orientation, `setNeedsUpdateOfSupportedInterfaceOrientations` and the existing scene geometry request. No gates were removed and no simulator result is claimed for that attempt.

[GitHub run 46224383407](https://github.com/BananaOnGitHub/Streamside/actions/runs/46224383407) for `06ef2962720a5903eebe335b6d40e2d36b513820` passed iPhone SwiftUI component compilation and linking, but the standalone macOS model executable could not compile the dock rectangles: Foundation exposed the C structure without importing the CoreGraphics Swift overlay (initializers, geometry methods and Equatable conformance). The shared layout and its separate model fixture now explicitly import CoreGraphics. The same geometry and all assertions remain required; no simulator result was reached in this attempt.

[GitHub run 46230347669](https://github.com/BananaOnGitHub/Streamside/actions/runs/46230347669) for `be93a5ad51f0d6506ed8dd649d7439c109f2a22c` passed iPhone compilation/linking, the mini-player geometry and ownership fixtures, and the coordinate-test app build. The first coordinate case, the existing chat catch-up test, failed immediately after its generic scroll-view swipe. The screenshot and accessibility hierarchy show the last synthetic row still at the bottom (viewport y=348.3–784, row y=762–780). The chat implementation had not changed from the prior device-confirmed build; the evidence does not establish why the swipe failed to move. The test now uses an explicit in-viewport finger drag in the unoccupied part of the transcript and checks actual row/viewport geometry at the initial edge, after the drag and after incoming messages. It still requires real scrolling, the unread count and catch-up marker, and all subsequent composer/artwork assertions. The synthetic failure screenshot and validation receipt are retained privately under `artifacts/ci/be93a5ad51f0d6506ed8dd649d7439c109f2a22c/failure-evidence/`. No component was admitted, and the mini-player coordinate gate had not yet run.

[GitHub run 46231654843](https://github.com/BananaOnGitHub/Streamside/actions/runs/46231654843) for `d040119e6504656881c3f9447876adc03cf16990` passed iPhone compilation, the mini-player geometry/ownership models, the corrected chat drag/catch-up/composer/artwork gate and marked-content coordinate gate. The pre-existing glass player-controls motion gate then failed: both vertical directions had four synchronized edge regions, while horizontal entry covered progress 0.013–0.997 with four regions and no invalid observed frames but zero early-region observations. The all-edge early interval is a required measurement, not an optional result; the run cannot establish synchronization there. The synthetic failure screenshot and receipt are preserved. To give hosted rendering more observation time, the fixture-only frame/pixel sampling scale changes from three to five, with a correspondingly larger bounded sample budget and rendered-endpoint deadline. All original movement, early-region, pixel, range and synchronization thresholds are unchanged. Actual phone animation durations, reversal and input/auto-hide tests remain at scale one. No component was admitted; the later mini-player coordinate gate was not reached.

[GitHub run 46233623608](https://github.com/BananaOnGitHub/Streamside/actions/runs/46233623608) for `48c92c44856fc8b73094a78596d612e24b813fbb` passed iPhone compilation, all model/lifetime fixtures, and the first eight coordinate cases (including both glass/plain controls with the stricter observation time). The ninth case passed the regular and compact dock geometry, scroll-triggered collapse, reopen from both modes, retained single surface/player identity, and stop/dismissal interactions. Its final fixture retirement-status lookup timed out: the failure hierarchy exposes a visible static text with label `Stream retired` but identifier `dock.fixture.feed`, inherited from the parent list; the screenshot confirms that text and the restored two-item bar. The fixture only emits that label when the stopped native stand-in has phase zero. Remove the unused parent identifier and query the unique, exact visible retirement label, additionally requiring disappearance of both player actions and presence of both normal tabs. The screenshot archive and failed receipt remain local. No component was admitted on this attempt; the complete corrected ninth case is still required.

### Verified in-app mini-player package

[GitHub run 46236811088](https://github.com/BananaOnGitHub/Streamside/actions/runs/46236811088) for `84f221f3a308bb759101c66563884da490d9e265` passed both Apple and ABI jobs. All nine coordinate cases passed, including the new dock interaction case, and both geometry/ownership model markers were present. All 183 local source/donor checks and 83 component retrieval checks passed. Component archive SHA-256: `9b56901ffed36acdd2fa28039ae5a27095415d08064ecf99a88d3741e2f619a3`.

Local assembly from the pinned Twitch 32.2 donor (build `263241857361451067`) produced `artifacts/native-frontend/mini-player-84f221f/StreamsideNativeProof-Twitch32-native.ipa`, 196,794,432 bytes, SHA-256 `72eb419700d5b63e5499e86d56fd06f1bea661df6e30360c4b132417a148952a`. ZIP integrity passed. Real IVS continuity and audio during minimize/compact/reopen, transition appearance, account and background lifecycle, and runtime counters still require physical-device testing. The device-confirmed reserved-chat/pause package remains available for rollback.

### Mini-player visual polish and keyboard geometry

The first device mini-player package was positively reviewed. Four visual defects remained: the native video overlapped the channel information when the keyboard shrank the theatre's controls independently; a moving black region crossed above the tab bar during compact collapse; the X appeared before the moving video settled; and dock retirement waited on native shutdown before the visible removal.

The shell now calculates one centered 16:9 theatre rectangle from its actual safe-area viewport, including the reduced keyboard height, reserving space for the info/chat/composer. `TheatreVideoSlot` gives controls and warning media exactly the same dimensions as the persistent UIView, so the header and its controls cannot independently shrink into the details. Normal portrait sizing remains unchanged when there is adequate room. The navigation surface now composites in front of the media during the diagonal compact morph; tab contents are clipped to their rounded region, and glass extraction is isolated from the native video layer. This avoids the media covering the menu while the two rectangles temporarily intersect.

The stage uses an explicit visual-mode animation transaction. The dock's X only becomes visible/hittable after the geometry animation reports completion (then fades in over 180 ms); iOS 16 uses a bounded arrival fallback, and Reduce Motion skips travel. Explicit X close publishes a closing state and mutes the existing player, then fades video, glass and X together over 220 ms while restoring the regular tabs. Native retirement occurs at the fade completion (iOS 16 timed fallback), with a 1.2-second owner watchdog if the visual callback cannot run. The watchdog/completion carry the exact item ID and cannot retire a replacement. Account loss and the existing background/replacement paths remain immediate. No extra media request or view is created; scrolling cannot move a card during closing.

The model fixture checks reduced-height aspect/spacing, closing state retaining a muted single player until retirement, double-close/reopen rejection, and stale completion safety. The coordinate gate exercises the production video slot with a real synthetic UIKit surface and a focused composer, constraining the fixture viewport even when the host keyboard is hardware-connected. It requires the rendered surface and controls to match in both sizes, the header to remain below the video, both dock layouts and same-player reopening, and close to observe a live muted facade before phase-zero retirement. The actual compositor appearance during motion and IVS timing/audio still require physical-device validation. No account/channel names or chat content are retained from the supplied screenshots.

[GitHub run 46245069521](https://github.com/BananaOnGitHub/Streamside/actions/runs/46245069521) for `3df2af5eeac147d25e8903cd80037ffd9169b872` passed iPhone compilation, updated keyboard-sized geometry and fade-before-retirement ownership models, coordinate app compilation, and chat catch-up/artwork. The existing marked-content coordinate case failed before entering its editor: after the test's generic accessibility tap, the original `Local test stream` navigation row and `No local test stream` status remained visible, with no destination switch. The screenshot and hierarchy confirm no navigation; they do not identify why the input delivery missed. The unchanged editor fixture now taps the actual visible leading row text and, only if the original status and still-hittable row prove it remained on the original screen, permits one logged disclosure tap. Both create and remove still require real editor navigation and all actual switches/save/removal assertions. The owned screenshot and failure receipt are retained locally; no component was admitted and the updated dock coordinate case was not reached.

### Verified dock polish package

[GitHub run 46246757111](https://github.com/BananaOnGitHub/Streamside/actions/runs/46246757111) for `45942eb083accb2504a3209bfb66ea74017cefff` passed Apple and ABI validation. All nine coordinate cases passed, including the strengthened keyboard-sized header/native surface alignment and fade-before-retirement mini-player case, as did 183 local tests and 83 retrieval checks. Component archive SHA-256: `fc585757494724ca61d3a1704815d777e4f0b2035d59a7703d4abc14cc0c8d9c`.

Local assembly from Twitch 32.2 build `263241857361451067` produced `artifacts/native-frontend/mini-player-polish-45942eb/StreamsideNativeProof-Twitch32-native.ipa`, 196,807,832 bytes, SHA-256 `a66813dba831a03aba75adfa24c101946ea6c0cd7d7498a4cc2c703ff55c5bfd`. Archive integrity passed. Actual IVS keyboard response, visual compact-bar occlusion, X fade timing and native shutdown smoothness still require device confirmation. The preceding device-confirmed mini-player package remains available for rollback.

### Compact theatre details and dock viewport

Device review of the preceding dock polish found the closing behavior improved, but the theatre details still consumed too much of the keyboard-reduced chat area. The compact dock transition also still temporarily masked feed rows beyond the moving player. The screen-wide edge of that mask suggests the list's animated bottom safe-area inset, rather than only overlap between the video and tab bar. This remains a hypothesis pending device retest.

Composer focus now selects a one-line, horizontally scrollable info strip containing the same channel identity, full title and playback status/actions. SwiftUI's type-erased stack layout preserves the views while they move between the normal vertical arrangement and compact row; visible details animate on focus changes, and hidden details remain hidden. Reduce Motion disables that reorder animation. The existing keyboard-aware video geometry and player ownership are unchanged. Followed list clearance now lives in a transparent trailing content row instead of a bottom safe-area inset: changing the dock height no longer changes the actual list viewport, and the final channel can still be scrolled above the dock.

The coordinate fixture shares the new info strip and clearance row. Its additional assertions exercise stacked-to-horizontal-to-stacked layout, a horizontal drag that exposes the playback status, and actual list container height/bottom inset observations across scroll-triggered mini-player compaction. The native video surface alignment, media ownership and stop assertions remain in place. Real-device testing must still confirm the visual interpolation, available chat space and absence of the temporary black mask; simulator geometry alone cannot establish the IVS compositor's behavior.

[GitHub run 46255904811](https://github.com/BananaOnGitHub/Streamside/actions/runs/46255904811) for `5829787f9e11aee00f4c9aa2dc724bbe75c40d80` passed the Apple gates, including all nine coordinate tests and the expanded mini-player case; the 183 local tests, 83 retrieval checks and documentation integrity check passed as well. The verified component archive SHA-256 is `5643aa8c8a10ec71f2975d326439e47d0345f8fa5c9606e8a652659e32499807`.

Local assembly from Twitch 32.2 build `263241857361451067` produced `artifacts/native-frontend/mini-player-keyboard-5829787/StreamsideNativeProof-Twitch32-native.ipa`, 196,816,048 bytes, SHA-256 `eda4e243624bcaca2c40fef0ed7b5f5d3cdf7bfadf63c21448ff17cce0c3d873`. Archive integrity passed. The preceding verified package remains available. Physical-device confirmation of the keyboard-space improvement, header rearrangement animation and masking fix is pending.

### Persistent browsing dock and concurrent muted previews

Device validation of the keyboard-header package confirmed both the compact detail arrangement and removal of the transient feed mask.

The persistent stage is now the outer SwiftUI window owner's content, with the UIKit profile navigation controller embedded beneath it. A profile push or interactive pop no longer replaces the stage containing the primary IVS surface or the tab bar. Feed and profile share bottom content clearance, without changing their visible scroll viewports. The source-anchored Quick Look overlay remains above the window owner, so the dock is blurred with the rest of the browsing surface and cannot receive touches through the modal preview. A profile Watch closes the profile before entering theatre; selecting the existing dock video from a profile similarly dismisses the inline preview before expansion. A theatre-to-profile action minimizes the primary instead of retiring it. Settings and other modal presentations remain above the persistent stage.

A docked primary can coexist with one independently muted native Quick Look or profile player. The serial audio-session manager captures the original configuration once, admits a preview without installing Ambient over an audible lease, and restores or downgrades configuration only when the relevant owners leave. The shared native playback service lifetime is retained while either player is active; filtering and authorization behavior are otherwise unchanged. Watch still follows the existing guarded handoff and retires the old primary before promoting the secondary. Selecting the already-playing channel uses the existing primary rather than restarting it. No new credential or donor integration is involved.

A secondary chooses an available video rendition at or below 360p where possible during overlap; if the primary buffers it stays at or below 160p where available until the primary ends or the preview is dismissed. If no rendition is within the ceiling, the lowest advertised video rendition is selected. This temporary policy does not change per-channel preferences; promotion restores the saved selection. The primary's selected quality is never changed by browsing. Resolution availability, startup bandwidth and actual concurrent IVS audio behavior remain device-dependent.

The composer uses a vertical SwiftUI text field with a one-to-three-line range, retaining its send affordance, character validation, draft and focus handling. Above three lines the field scrolls internally.

The expanded gate exercises the real nested browsing navigation with a live synthetic primary surface, a muted secondary during a profile push and anchored preview, continuation after dismissal, same-channel reuse and secondary takeover. The native synthetic facade separately checks concurrent mute before load, unchanged primary audio category/mode/activation and quality, preview-only resolution limits, ordered retirement and same-player promotion, with mandatory receipt keys. The chat coordinate gate now enters and sends a wrapped draft and requires bounded growth and draft preservation during keyboard dismissal. These tests do not exercise Twitch network quality or the real IVS audio pipeline.

[GitHub run 46337268273](https://github.com/BananaOnGitHub/Streamside/actions/runs/46337268273) for `8e5e54c8174df06b055181f776019cc0d4be7fda` passed all Apple gates, including nine coordinate cases, concurrent preview ownership/audio/quality receipts and wrapped chat delivery. The 183 local tests and 83 retrieval checks passed. Component archive SHA-256: `a0f15721dc07b0f0fad37f219d4807f51fba6b4c5a7cc76a270c121c7ac0bc10`.

Local assembly from Twitch 32.2 build `263241857361451067` produced `artifacts/native-frontend/persistent-dock-8e5e54c/StreamsideNativeProof-Twitch32-native.ipa`, 196,827,303 bytes, SHA-256 `788a06cead9d5be587dc60e411f3fc7bac749e60018ee33fd60e27fe28962b4d`. Archive integrity passed. Physical-device validation of persistent navigation, concurrent IVS audio and playback, quality prioritization and multiline composing remains pending.

### Retained profiles, matching dock ownership and chat treatment

Device review confirmed the preceding persistent dock package, including concurrent muted previews and wrapped composition. The new profile Watch and dock expansion paths keep the original UIKit profile controller beneath the theatre instead of popping it. The browsing controller disables hit testing, accessibility and edge-pop gestures while covered; minimizing restores the same profile and its existing state. An explicit theatre request to view a different channel can still navigate to that profile. Watch relinquishes the inline facade and detaches its surface before handing it to the root player; replacing a dock no longer publishes an intermediate idle presentation. Covered or off-tab profiles retire their secondary, and returning only restarts a preview when eligible. A matching docked channel displays “This stream is playing” with a Watch affordance that expands the existing player, without a second request or decoder.

The anchored preview action rows retain their UIKit button hit regions and use an immediate full-row highlight, fading out on release (no release animation under Reduce Motion). On-device appearance still requires confirmation. Chat recognizes the optional Twitch IRC `first-msg=1` tag on the individual message (see [IRC tag reference](https://dev.twitch.tv/docs/chat/irc/#privmsg-tags)); other values and missing tags remain ordinary messages. A rounded purple background and border encompass the avatar and message, including rich text, while leaving all existing text colors unchanged. Increased Contrast strengthens the outline. No chatter tracking or new chat data retention is introduced.

The shared profile lifetime model and nested UIKit fixture check concealed secondary retirement, retained profile state, matching-channel notice/no allocation, same-facade reopening, and different-channel Watch takeover without an idle mode. The Quick Look fixture checks the actual UIKit pressed/released fill and unchanged touch bounds. Parser and chat coordinate tests require explicit first-message metadata and a distinct rendered row background versus the following ordinary message from the same synthetic user. Component admission requires these new receipts in addition to previous mandatory gates. Hosted compilation and real-device tests remain pending.

[GitHub run 46378931698](https://github.com/BananaOnGitHub/Streamside/actions/runs/46378931698) compiled successfully and passed the first-chatter rendering and Quick Look feedback checks, but the mini-player fixture failed immediately after a different profile's preview transferred to theatre. The snapshot showed the takeover succeeded while the surface-identity monitor still reported the old observation. Its SwiftUI task was attached outside the item identity and did not restart on replacement, so it continued measuring the retired facade. The fixture now keys the observation task to the actual item ID and exits stale observers; it still requires the new player's actual surface to remain attached to the same container and retain one start. The subsequent mini-player assertions and component admission were not reached in that run.

[GitHub run 46390668007](https://github.com/BananaOnGitHub/Streamside/actions/runs/46390668007) passed compilation and earlier simulator gates, but the mini-player test failed at a combined instantaneous hittability assertion immediately following the profile push. The retained screenshot and accessibility snapshot showed the profile, both players, and all three dock controls in their expected positions; the combined assertion did not identify which target was transiently non-hittable. The test now waits separately for the MiniPlayer, Followed tab, and Stop controls to become hittable, retaining the subsequent real MiniPlayer tap and all ownership checks. The later takeover assertions were not reached in this run.

[GitHub run 46491378875](https://github.com/BananaOnGitHub/Streamside/actions/runs/46491378875) compiled successfully and passed the first-chatter pixel check, then failed earlier in the pre-existing chat composer size assertion. The failure hierarchy shows a focused 64.3 pt multiline field and a Ready send button; XCTest made repeated multi-second accessibility requests before its five-second settling deadline. The composer implementation is identical to the previously device-confirmed 8e5e54c build. There is no evidence that reverting the new profile, preview-feedback or first-chatter features would address this failure. The test now reads a single field frame per poll, allows 15 seconds for remote accessibility settling, reports the empty and measured heights on failure, and retains the same growth bounds and subsequent draft/send assertions. The mini-player checks were not reached in this run.

[GitHub run 46494933560](https://github.com/BananaOnGitHub/Streamside/actions/runs/46494933560) passed the chat composer and preceding gates, then isolated the recurring dock failure to the Stop button's hittability over the profile. XCTest repeatedly found the button for eight seconds; the failure hierarchy shows its 44 pt frame overlaps the larger Expand button. That is a competing input region rather than evidence of a general runner timeout. Expand now excludes the Stop touch area once the close control is available, leaving the visual geometry and full close target intact. The coordinate gate checks the visible close target's dimensions, actually taps it while a profile is retained, requires the dock to retire without opening theatre, and verifies the profile resumes its inline preview. The existing later Stop and ownership checks remain. The passive UIKit host also explicitly binds a different surface when SwiftUI reuses it, without reclaiming a deliberately detached surface on an outgoing profile update. This addresses the earlier unresolved surface observation without restarting any player. The next hosted build uses the assigned Codemagic M2 slot.

[Codemagic build 6b0ddc5bae3def2365e7460d](https://codemagic.io/app/6b0dcfb6f1a69c95a26ba2c2/build/6b0ddc5bae3def2365e7460d) for `c5c0fbb71af2ba6a90b938c6d54a6525e3d3f5e6` passed the build logging tests, VAFT playlist tests, `testChatCatchUp`, `testMarkedContentConsent`, and `testGlassControls`, then failed in `testPlainControls` waiting for the system share sheet `Copy` activity cell (`PlayerInputTests.swift:1018`). The streamed log shows the single remote accessibility IPC poll against `ShareSheet.RemoteContainerView` (`ActivityListView`) took 9.27 seconds (`96.33s` to `105.60s`), exhausting the 10-second `waitForExistence` budget after a single poll, while the failure snapshot and screenshot confirm the share sheet and its `Copy` `actionGroupCell` appeared. Production player and share code is unchanged; the test now allows 30 seconds for the remote share-sheet cell to settle (and 10 seconds for dismissal) while retaining the same `ActivityListView` query, tap, dismissal, and clipboard URL assertions.

[Codemagic build 6b0dedf6ae3def2365e74e6d](https://codemagic.io/app/6b0dcfb6f1a69c95a26ba2c2/build/6b0dedf6ae3def2365e74e6d) for `b8707125bb311cc756ae7a4f987cd27d51f4b73b` encountered heavy simulator host I/O (140.1s simulator boot; 74.7s `.xcresult` finalization on `testMarkedContentConsent`), passed `testChatCatchUp` and `testMarkedContentConsent`, then failed in `testGlassControls` waiting 5 seconds for `PasteButton` (`read-clipboard`) to report enabled after `player.copy` (`PlayerInputTests.swift:982`) after a single 3.23s `Find` poll, followed by a 120s `.xcresult` finalization timeout. Production player and pasteboard code is unchanged; `readCopiedLink` now allows 15 seconds for `PasteButton` readiness, shared coordinate `wait`/`waitValue`/`tap`/`assertDismissed` helpers allow 10 seconds for loaded accessibility IPC, and `controls_ui.py` allows 240 seconds for `.xcresult` finalization without changing any test assertion or execution deadline.

[Codemagic build 6b0df3a3ae3def2365e750bd](https://codemagic.io/app/6b0dcfb6f1a69c95a26ba2c2/build/6b0df3a3ae3def2365e750bd) for `890afad996cc51a919d5309ae63c56665fb6d961` passed `testChatCatchUp`, `testMarkedContentConsent`, `testGlassControls`, and `testPlainControls` (both share-sheet `Copy` and `PasteButton` checks), then failed in `testPreviewPanelLayoutAndActions` at `PlayerInputTests.swift:878` (`Failed to get matching snapshots: Timed out while evaluating UI query.`). While `AVQueuePlayer` was prerolling (`ready=false`), `quicklook.card`, `quicklook.bounds`, and `fixture.preview-video` coincided with 32-59 second accessibility snapshot stalls; suspected fixture-side contributors were that `FixtureVideo.accessibilityValue` queried `AVPlayer`/`CMTime` synchronously on the main thread during every hierarchy snapshot and `PreviewMotionProbe` walked up to 3,000 CALayers per display-link frame even outside `--check-hold-motion`. Production preview code is unchanged; `FixtureVideo.accessibilityValue` now avoids synchronous `AVPlayer`/`CMTime` reads before `isReadyForDisplay`, `PreviewMotionProbe` runs only under `--check-hold-motion` alongside `HoldMotionProbe`, and `testPreviewPanelLayoutAndActions` scopes its panel queries inside `quicklook.bounds` with 15-second existence timeouts while retaining every layout, decoded-video, corner-clipping, and single-player handoff assertion.

[Codemagic build 6b0dfcdeae3def2365e75497](https://codemagic.io/app/6b0dcfb6f1a69c95a26ba2c2/build/6b0dfcdeae3def2365e75497) for `8458e6f29fb8affc5d30e06e58e1f5858d528949` passed `testChatCatchUp` (86.7s), then reached the final `app.terminate()` of the seventh consent case in `testMarkedContentConsent` at `295.96s` before `controls_ui.py`'s 300s per-case execution timeout intervened (8 separate app launches with 10-15s automation session setup each). `testMarkedContentConsent` now shares the 600s multi-launch execution limit with `testPreviewPanelLayoutAndActions`, retaining all assertions and gates unchanged.

[Codemagic build 6b0e0380ae3def2365e75718](https://codemagic.io/app/6b0dcfb6f1a69c95a26ba2c2/build/6b0e0380ae3def2365e75718) for `57f2460c5be416fb63eb89c49e478463a49389df` ran from `2026-11-30T23:15:22Z` to `2026-11-30T23:55:51Z` (40m29s) and ended with `"status": "timeout"` against the 40-minute `max_build_duration` in `codemagic.yaml`, publishing no artifacts (`ARTIFACTS: []`). The recovered validation script log confirms iPhone SwiftUI compilation, native linking, ad-hoc signature verification, model and lifecycle fixtures, and seven of nine coordinate gates passed: chat catch-up (160.6s), marked content (248.2s), glass controls (252.9s), plain controls (213.1s), preview panel (394.8s), thumbnail hold/tap including source motion (149.7s), and channel profile (177.1s). The eighth gate, `testProfilePreviews`, started and was still finding the synthetic social-link element during its long-press check at 16.21s when the log ended. There is no failed assertion or completed case result for this gate; `testMiniPlayerDock` never started. Publishing and component validation did not finish. Every gate that failed in the preceding Codemagic runs passed on this revision; the four intervening changes are confined to tests, fixtures, test harness deadlines, and investigation records. The remaining blocker observed on this run is the outer workflow time limit, not a demonstrated regression in production code. A subsequent run should allow adequate overall time for the loaded simulator (for example, 60 minutes on the team runner) while keeping all nine coordinate gates and their execution/finalization limits intact. The dock fix remains unvalidated until those remaining gates and component verification pass.

### Theatre burst load and local zoom

The device review of the Twitch 32.2 package assembled from `99f887f` confirmed the prior dock/profile and first-chatter changes functioned. The 60-minute Codemagic team run ([6b0e1416ae3def2365e75d39](https://codemagic.io/app/6b0dcfb6f1a69c95a26ba2c2/build/6b0e1416ae3def2365e75d39)) completed all mandatory Apple gates; the Apple compilation and simulator stage took 1,947.9s. Verified component archive SHA-256: `c8bc8f863af86a04a4832a8d3c6fcbdec42ea07c6fd4841f345cfe463d3beaaa`. The local IPA passed ZIP integrity (SHA-256 `8657e175b1be78456970e0e60a973215d356ab537cbcd11abc09fd553fd84ae3`).

The next device report described second-long chat stalls and player control frame skips under heavy message throughput. The pre-change receiver awaited a main-actor update for every socket frame, while the transcript eagerly laid out all 200 rows and reparsed rich tokens during layout and artwork visibility updates. These are plausible sources of contention, not a measured device profiling result. The new receiver has a structured, bounded 512-event FIFO and a wake-on-demand 75ms coalescing window off the UI actor. It preserves order, duplicates/moderation semantics and backpressure rather than scheduling unlimited main-actor tasks or dropping removals. The transcript applies rolling-window eviction in bulk. On iOS 18+, lazy row layout and semantic bottom-edge following replace repeated full-stack measurement and offset state updates; iOS 16/17 retain the geometry fallback. Rich emote/cheer parts are memoized with bounded theme/catalogue-aware entries; visible-row artwork and avatar request bounds remain intact. Reading pause, catch-up marker and normal immediate/nonanimated row presentation remain in place. The first-time chatter surround gains a small purple #1 badge aligned at the top-right fillet's 45-degree outward normal.

Theatre pinch and one-finger pan operate on the existing passive native media surface, with normalized focal coordinates, bounded offsets and 1–4x magnification; the overlay controls and chat viewport remain independent. Zoom is separately observed to avoid publishing playback or shell state on pinch frames. Minimizing restores full size before entering the MiniPlayer; there are no zoom gestures in the dock, late theatre gesture updates are rejected, and another stream begins at 1x. No SDK reparenting, stream fetch, playback configuration or RN path is introduced. The coordinate fixtures require the badge, a 1,024-message synthetic burst with mixed rich/wrapping/moderated rows concurrent with control collapse, and a real pinch that crops a UIKit edge patch without moving or restarting the media host, then verify 1x on dock expansion. Model fixtures also require exact FIFO delivery through moderation/eviction, focal geometry, the 4x clamp and dock reset. Physical-device checks remain necessary for chat latency, actual animation frame pacing and IVS render quality.

[Codemagic build 6b0e62c0ae3def2365e776fa](https://codemagic.io/app/6b0dcfb6f1a69c95a26ba2c2/build/6b0e62c0ae3def2365e776fa) for `ae4731c89f347eb1632e821baacadab8cdd053f2` passed iPhone compilation, bounded ordered burst delivery, zoom geometry, playback ownership fixtures and the coordinate-app build. It failed at the first `testChatCatchUp` drag assertion, before incoming-message or new zoom interaction checks. The failure hierarchy has the chat viewport at y348–784, earlier messages 23–41 within it, and no mounted message 60; the actual drag had moved away from live. Indexed accessibility queries consumed the five-second allowance and began resolving nonexistent/recycled element indexes after the LazyVStack changed its mounted rows. The assertion now samples exact stable fixture message labels spaced across the transcript and requires an earlier row inside the actual viewport when the last row is virtualized. A mounted last row must still be below the viewport. The unread-count, subsequent reading-position and catch-up checks remain required. No production change or enlarged execution deadline is applied for this failure.

[Codemagic build 6b0e661fae3def2365e777fe](https://codemagic.io/app/6b0dcfb6f1a69c95a26ba2c2/build/6b0e661fae3def2365e777fe) for `08f5993c212a4f1ccc0447ba05e00f47095b488c` passed six coordinate cases, including the new 1,024-message stress case, first-chatter badge, both control styles, marked consent and preview/thumbnail interactions. It failed in the existing `testChannelProfile` edge-pop check after successful profile features and link previews. The failure snapshot shows Home still open and the previous fixed swipe height (y367, 42% of the screen) aligned with the nested social-links scroll view (y354–378); the cause of the missed gesture is not proven. The fixture now exposes the actual native navigation owner's settled predicate after a push and initiates the real leading-edge swipe beside the measured plain biography, outside nested horizontal controls. It requires a hittable root opener and disappearance of the profile close button after the swipe. All profile actions and subsequent gates remain mandatory. Production navigation code is unchanged; mini-player gesture validation has not yet run on this revision.

[Codemagic build 6b0e6f18ae3def2365e77b1e](https://codemagic.io/app/6b0dcfb6f1a69c95a26ba2c2/build/6b0e6f18ae3def2365e77b1e) for `6396669f36143d0bdf956119bf006c3699635c46` again passed the first six coordinate cases, including the burst and badge, but the native profile edge swipe still failed after the settled marker and corrected gesture position. This rules out the previous fixture-only correction as sufficient. The profile navigation controller now reconciles its native edge-pop recognizer's delegate and enabled state when loading, completing a push/pop or revealing/covering the browser, and gives that edge recognizer precedence over competing profile pans. On iOS 26 the separately documented [content-wide pop recognizer](https://developer.apple.com/documentation/uikit/uinavigationcontroller/interactivecontentpopgesturerecognizer/) is disabled so interior Home/About and social carousel swipes retain their own behavior. The stock interactive edge transition and root-owned playback stage are unchanged. The fixture requires the actual native edge recognizer to be enabled with the expected delegate and records recognizer begin/end/cancel callbacks, then still requires a real edge swipe to dismiss the profile. The exact reason UIKit missed the earlier gestures is unconfirmed; this change will require the same full simulator suite and device navigation regression review.

[Codemagic build 6b0e9837ae3def2365e78cab](https://codemagic.io/app/6b0dcfb6f1a69c95a26ba2c2/build/6b0e9837ae3def2365e78cab) for `616230553df3c052426e9ecec5b0165b5f2d13f3` passed compilation, chat, marked consent and glass controls, then exhausted the 300s execution allowance during `testPlainControls`. The plain-controls log already contains successful clipboard round trips, resolution menu, rendered motion and opacity pixel receipts (the latter at 284.95s); it also successfully exercised subsequent mute toggles and a video tap after auto-hide, but was still completing the hold-control and remaining style/action checks at 297.88s. There was no failed assertion before cancellation. Individual accessibility/input operations stalled 15.7s, 20.7s, 14.2s and 13.9s. The two equivalent clipboard/motion/control suites now have a bounded 450s execution allowance each. All assertions, exact selected-suite completion checks, startup and finalization deadlines, other per-case limits, and workflow cap remain unchanged. The latest run never reached the native profile edge-pop fix or theatre zoom coordinate check.

[Codemagic build 6b0ee4d17db6af2a27661b24](https://codemagic.io/app/6b0dcfb6f1a69c95a26ba2c2/build/6b0ee4d17db6af2a27661b24) for `a677cfc0d169f01e848b4cb0fc5e2fda5cfb100d` failed during `testChatCatchUp`'s rich-row geometry poll after the scroll, first-message badge and composer interactions had passed. Its failure hierarchy places the entire loaded rich row at y756–779 within the actual chat viewport y348.3–784, with the two 46×23 artwork slots and five-point bottom clearance. This is positive layout evidence, not a successful test result. The test now scopes its rich-row queries to the matching accessibility element type, measures the current viewport on each poll (the previous fixed snapshot could precede composer/layout settlement), and allows 15s for asynchronous accessibility snapshots while retaining the same full-containment, live-edge, artwork-size, and no-reflow conditions.

To stop early completed assertion failures from hiding the outstanding profile and zoom checks for repeated builds, the coordinate driver now preserves and reports every **conclusively completed** failed single-case XCTest result (exit 65, expected start/failure and selected-suite footer), then runs the remaining independent cases. The entire validation still fails and no components are published if even one required case failed. Missing/ambiguous results, test timeouts and other infrastructure failures still stop immediately; no assertion is retried or treated as passing. Bounded screenshot evidence is collected by case in one archive. The host tests cover multiple completed failures, all subsequent gate execution and evidence retention, while retaining the existing fail-fast behavior for unclassified failures.

[Codemagic build 6b0eedf57db6af2a27662005](https://codemagic.io/app/6b0dcfb6f1a69c95a26ba2c2/build/6b0eedf57db6af2a27662005) for `39af0da5091b2aab514077d76b33a2cb44c744a9` began with a heavily delayed automation setup (53.86s into the test), then failed the chat drag observation again. The hierarchy explicitly shows messages 18–36 visible in the viewport and message 60 outside/virtualized, despite retries failing to resolve the exact older labels. Xcode subsequently exhausted the 240s result-finalization cap, leaving an incomplete result bundle. The aggregate runner correctly terminated on that infrastructure failure rather than treating it as a finalized assertion result. The chat fixture now uses a boolean threshold from actual SwiftUI ScrollGeometry (a 44pt gap exceeds the synthetic final row's height) combined with the real timeline's paused state, exposed as one stable accessibility label. A genuine finger drag, paused offset after new messages, unread count, catch-up action, live-edge row containment/marker and artwork checks are still exercised. It no longer enumerates or repeatedly polls offscreen message AX objects to establish the scrolled geometry. The geometry probe is fixture-only and emits no device/chat content. Upcoming runs prioritize the still-unvalidated theatre zoom and repeated native profile edge-pop checks before the rest, without skipping or reducing any of the nine existing required coordinate gates. The previous production chat/zoom changes remain unchanged.

[Codemagic build 6b0ef6bd7db6af2a2766246c](https://codemagic.io/app/6b0dcfb6f1a69c95a26ba2c2/build/6b0ef6bd7db6af2a2766246c) for `a25d05b200cfeb87844761e90fbc17177091fbaf` ran all nine independent gates, passing seven. It produced `THEATRE_ZOOM PASS` (real pinch, cropped UIKit pixels, unchanged viewport/host and 1x on dock expansion), passed dock/profile retention, chat catch-up including the 1,024-message burst and badge, plain controls, marked content, preview/thumbnail and profile previews. The aggregate build correctly failed and published no usable components due to `testChannelProfile` and `testGlassControls`.

The profile gate repeatedly missed a real leading-edge swipe despite the native recognizer being enabled with the intended delegate and the push settled; the fixture observer recorded no begin/end action. The hidden-bar, nested-scroll profile now uses one owned leading-24pt pan with horizontal directional admission, driving a public percent-driven UIKit navigation transition on the actual controller stack. No content-wide back gesture competes with tabs or the social rail, and normal stock pushes and explicit button pops remain intact. Short drags cancel back to the same profile; long drags finish, with RTL direction, Reduce Motion fade, and theatre-covered ownership respected. The gate checks the owned active recognizer, partial cancellation and actual committed edge swipe. This is a targeted navigation compatibility change after repeated stock-recognizer failures, not a proven diagnosis of the UIKit internals.

The glass-controls case failed at the *first* clipboard clear action, before copying: the accessibility hierarchy still showed the fixture's initial `Not copied` state after the 20pt-high fixture button was tapped. The fixture clear button now has a full 44pt hit region and the test explicitly awaits hittability and the clear result. It still clears the actual isolated pasteboard before every real copy/paste round trip. No production player or clipboard logic changed. The remaining CI assertions and packaging requirements are unchanged.


### Theatre inset and system Picture in Picture

Device review accepted the busy-chat, first-message badge, and theatre zoom build. A subsequent report showed the avatars reaching the left edge after theatre interaction. The modern transcript now places the leading gutter outside the lazy scroll content and uses a vertical bottom-edge position. The fixture checks the text inset across control collapse and expansion. The first-message badge uses a 20° tilt.

The pinned Twitch 32.2 IPA contains Amazon IVS Player 1.59.0 and declares the audio background mode. Its `AVPictureInPictureController (IVSPlayer)` initializer is validated from the donor's Objective-C category and checked again at runtime. PiP uses the current primary IVS layer and the existing playback audio session. Once the stream is visible and playing, iOS can start PiP on backgrounding according to the device's PiP setting. The player survives the brief activation handoff and stays attached while PiP is active. Returning to the app stops the floating window and reuses the same inline player. A paused stream, a preview, or a handoff that fails or runs out of time uses the background suspension path. Stop, account loss, and source replacement retire the controller with the player. The simulator exercises the delegate lifecycle with a stand-in and checks player, surface, and request identity across the handoff. Automatic PiP, audio continuity, and return animation require physical-device validation.
