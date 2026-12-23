# AppleRuntime (embedded JVM for TVBox `csp_*` JAR spiders)

`src/AppleRuntime.m` comes from the open-source project **Yingxia / tvbox-silicon**
(https://github.com/jo32/tvbox-silicon), licensed GPL-3.0, at commit
`685e3ada2a015cd80e857558856f215d6318f959` (2026-12-23).

The CI workflow `apple-runtime.yml` builds the companion static runtime archive
(`apple-runtime-ios.tar.gz`, release `runtime-ios-v1`) from the same upstream
source tree: patched OpenJDK Zero (`libjvm.a` + JDK class libraries), libffi,
Unicorn/Capstone/Keystone native bindings, and the JavaHost (`host.jar`,
`apple-bindings.jar`, dependency jars) including its Android API shims and
DEX-to-JVM conversion layer. Components carry their own licenses (OpenJDK
GPLv2+CE, Unicorn GPLv2, Capstone BSD, Keystone GPLv3, etc.), documented in the
upstream repository; this fork uses the runtime only for on-device TVBox JAR
compatibility inside cjplay.
