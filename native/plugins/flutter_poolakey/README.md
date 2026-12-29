# flutter_poolakey (vendored fork)

Cafe Bazaar's official Flutter in-app-billing wrapper, vendored at tag
`2.2.0+1.0.0` (Apache-2.0 — see `LICENSE-upstream.txt`).

Dart (`lib/`) and Kotlin (`android/src/main/`) sources are upstream's, unmodified.
`android/build.gradle` is rewritten so the module builds inside this app:
no private AGP 7.4.2 buildscript, no `jcenter()` — the plugin inherits the
root project's Android Gradle Plugin, Kotlin plugin and repositories
(`google()`, `mavenCentral()`, `jitpack.io`), and still pulls
`com.github.cafebazaar.Poolakey:poolakey:2.2.0` from JitPack.

Why vendored: the published plugin predates the AGP 8 / jcenter shutdown, and a
path dependency is reproducible without waiting for an upstream release.

When bumping: diff against `https://github.com/cafebazaar/flutter_poolakey` and
re-apply only the build file changes above.
