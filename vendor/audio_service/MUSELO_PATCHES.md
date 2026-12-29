# Local metadata and service lifecycle fixes

Base: published `audio_service` 0.18.19. `UPSTREAM_SHA256.json` records the 63
copied upstream files before edits. The example application is omitted; the
runtime sources, tests, documentation and MIT license are retained.

`android/src/main/java/com/ryanheise/audioservice/AudioServicePlugin.java`:
each audio handler owns one serial executor for `setMediaItem`, and
shuts it down when the handler is destroyed. Upstream creates a new executor
per call, so metadata conversion and publication can finish out of order. This
can overwrite a later lyric/title update with an earlier complete metadata item.
Queue updates now share the managed worker; see the queue lifecycle patch below.

`lib/audio_service.dart` adds an optional `androidPlaybackState` to PlaybackState,
including copy, equality and serialization. Android's plugin passes it atomically
to AudioService with the other state fields. AudioService can publish STATE_NONE
while retaining an active session and a ready service, matching original LX
metadata after a playback failure. Null restores the ordinary mapping. The root
app uses this only on Android for a failed load generation. The local message
subclass extends serialization without changing the global platform interface.
Device error tests check initial/runtime failures, paused/playing intent, explicit
play/seek recovery, repeated failed retry, buffered position and the reset to
ordinary session states after recovery. Host tests cover copy/null/equality.

`integration_test/metadata_order_parity_test.dart` exercises public TrackPlayer
metadata/title updates and actual Android MediaSession results. The test adds
4096 valid numeric metadata extras to each older native request to expose the
race, waits for both native responses, and checks the newest title and artist.
This is a conversion-cost fixture, not a claim about normal application payload
size or complete artwork/network behavior. The existing setup-pending test
also exposed the bug with two ordinary metadata updates.

Root `pubspec.lock` selects this local package. No global pub-cache file is
modified.

`lib/audio_service.dart` also releases the initialization guard when platform
configuration or the handler builder fails. Pending system callbacks receive
that initialization error, and a later init can configure and bind a fresh
handler. A successful handler remains initialized once, as upstream requires.
The application propagates service setup failure, disposes its partial audio
player, and clears the failed initialization Future before a retry.

Root `test/parity/audio_service_initialization_test.dart` uses the real mobile
MethodChannel adapter with controlled native replies to cover configuration and
builder failure, pending callbacks, retry and recovered metadata. The two
`player_service_initialization_*_test.dart` files cover application readiness,
serialized setup retries, recovered playback state and remote controls. These
are host tests, not Android service reconnection or audio decoding tests.

Artwork publication now invalidates pending cache/download results when the
media item becomes null. A memory-cache lookup failure for the current item
reports through `AudioService.asyncError` and still publishes text metadata;
an obsolete lookup failure is discarded. Downloads may finish and populate the
cache, but cannot publish the retired item after the clear.

Root `media_artwork_lifecycle_test.dart` covers delayed cache hits/misses and
downloads across clear/replacement, plus cache errors. `player_artwork_destroy_test.dart`
uses public TrackPlayer methods and a real loopback HTTP download/default cache
to check late publication after destroy. Native media channels are controlled;
these tests do not exercise Android bitmap decoding or notification rendering.

Native metadata tasks capture the receiving AudioService and messenger. The
single worker converts fields and decodes artwork into a local PreparedMetadata;
the main handler checks service/channel ownership before publishing. Closing the
handler invalidates queued work while completing replies. Metadata and bitmap
caches reject results from destroyed service instances, and an old destroy does
not clear a replacement instance pointer.

`tool/test_native_metadata_lifecycle.py` extracts the production dispatch,
conversion helper and destroy method bodies into a controlled JVM harness.
`tool/test_native_metadata_service.py` executes the service metadata/destroy
methods and the actual bitmap-cache insertion block with Android boundary stubs.
They cover 25 scheduled lifecycle cases, including normal ordering and errors.
They do not replace Android service, decoder or notification runtime tests.

Content-URI bitmap loading now closes its ParcelFileDescriptor in a finally
block after both decode passes, including null/error and cache-insertion paths.
Close IOException is logged without replacing the result or original failure.
`tool/test_artwork_descriptor_lifecycle.py` extracts the actual bitmap methods
into a JVM harness with real file handles and controlled Android/decoder
boundaries: 20 cases include 100 consecutive loads and exceptional exits.
This verifies explicit release attempts and normal OS handle closure; it does
not prove recovery from an actual close failure or Android provider behavior.

Native queue conversion now shares the metadata worker and handler shutdown.
Requests capture their service and messenger; conversion builds a local
PreparedQueue without populating the shared metadata cache. The main-thread
commit checks ownership and publishes the complete queue/cache together.
Retired work acknowledges cancellation; current conversion failures remain errors.
Service destruction clears its queue before listener callbacks, preserving a
replacement queue created by a callback.

`tool/test_native_queue_lifecycle.py` executes production dispatch/conversion,
service commit/cache/destroy and handler destroy methods with controlled JVM
worker, messenger and MediaSession boundaries. Its 21 scenarios include native
concurrent requests, lifecycle changes, invalid items, extras and queue indexes.
Dart's ordinary queue observer already awaits each reply, so native concurrent
ordering coverage is not evidence of a normal application queue-order defect.
The current app keeps its playback list separately from AudioHandler.queue.
These tests do not establish Android service reconnection or Binder behavior.

Native browser connections now own a generation. Late callbacks from released
browsers cannot complete a new configuration or replace its controller.
Configuration replies clear their owner before completion; overlapping requests
return an error without overwriting the pending one. Failure/disconnect/engine
detach resolves pending initialization, and failure releases the browser so a
later configure can reconnect. Suspension releases the old controller while
retaining MediaBrowser's automatic reconnection path. Reconnection unregisters
the old controller callback and updates the activity controller.

`tool/test_service_connection_lifecycle.py` executes actual client configuration,
browser callbacks/connect/disconnect and engine-detach methods on JVM with
controlled Android boundaries. Its 26 cases include reentrant replies, failure
retries, controller construction errors, stale callbacks and shared engines.
This does not verify actual Android process/service restart, playback-state
replay after service recreation, Binder behavior or full reconnection latency.

Listener registration belongs to the live Flutter engine, while each service
instance owns its attached listener. A recreated service reattaches the retained
registration. Engine detach explicitly unregisters only its own handler. Service
destroy clears its instance reference before calling the handler, and an obsolete
service neither clears replacement caches nor invokes the live engine's destroy
hook. The old service still releases its own session, artwork cache and wake lock.

`tool/test_service_listener_ownership.py` extracts actual listener declarations,
init/unregister/destroy, the onCreate attachment prefix, onPlay and the engine
handler teardown block. Fourteen controlled JVM cases cover retained/replaced
handlers, reentrant destruction, shared-cache ownership and engine detachment.
No automatic playback-queue restoration is introduced. Original LX does not
implement a MediaBrowser directory, and the current Flutter handler returns
default empty browsing results; rich browsing is not an unported Muselo feature.

Real media key intents now delegate to the same MediaSessionCompat callback
used by original LX's ButtonEvents. This preserves AndroidX/framework fallback,
explicit play/pause routing, action checks and delayed single/double-tap handling.
Notification PendingIntents retain the two custom bypass keycodes; the superclass
processes pending AndroidX taps before those explicit notification commands.

`tool/test_media_button_dispatch.py` runs production callback bodies against
original ButtonEvents and AndroidX 1.7.0 source methods. Its 28 cases use controlled
state and Handler timing; API27 coverage checks framework delegation only, not
the platform's later dispatch. It does not prove actual hardware/OS remapping.
PlaybackState also supports an optional androidPlaybackActions mask with copy,
equality and wire serialization. Null keeps upstream defaults; zero disables
all transport actions. Muselo supplies its configured capability bits from its first
handler state, independently of notification buttons, matching original options.
Native code consumes the optional long without auto-enabling unrelated actions.
The callback comparison supplies identical action masks; separate native mask
and Dart channel tests cover the application-to-native capability contract.
