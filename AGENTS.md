# AGENTS.md

## Cursor Cloud specific instructions

This repository is a single **Java 8 / Maven** project: a SOAP **client SDK/CLI** for
Microsoft SQL Server Reporting Services (SSRS) / Power BI Report Server (PBIRS). There is
no web UI, no REST server, and no long-running service — it builds a JAR that calls
external SSRS SOAP endpoints (`ReportService2010` / `ReportExecution2005`) using NTLM auth.

### Toolchain (non-obvious)

- **Must build and run with JDK 8.** The `pom.xml` targets Java 1.7 and deliberately
  omits/excludes `jaxb-runtime`, so it relies on the JAXB implementation bundled in the
  JDK 8 JRE. Running on JDK 11+/17/21 fails at runtime with
  `ServiceConstructionException` / `JAXBException: Implementation of JAXB-API has not been
  found`. JDK 8 is installed and set as the default `java`/`javac` via `update-alternatives`
  (JDK 17 is also installed only because JDK 21 — the image default — cannot compile
  `source/target 1.7`; do not use 17/21 to *run* the SDK).
- Maven is installed system-wide (`mvn`). The Maven dependency cache (`~/.m2`) is warmed by
  the startup update script.

### Build / test / lint

- Build: `mvn clean package` (produces `target/reporting-service-j18-v2-0.0.1-SNAPSHOT.jar`
  and a `-jar-with-dependencies.jar` fat jar).
- Tests: none configured — `mvn test` prints `No tests to run`.
- Lint: none configured (no Checkstyle/SpotBugs/etc.).

### Running the SDK (important gotchas)

- **Do not run the fat jar for SOAP calls.** `maven-assembly-plugin`
  (`jar-with-dependencies`) clobbers CXF's merged `META-INF/cxf/bus-extensions.txt`, so the
  fat jar throws `No binding factory for namespace http://schemas.xmlsoap.org/soap/
  registered`. Also its manifest `Main-Class` (`com.datamatics.ClientWrapper`) does not
  exist in the repo. Run against the **exploded dependency classpath** instead, e.g.
  `target/classes` + `mvn dependency:build-classpath` (or `mvn exec:java`).
- The demo main `com.dl.report.client.SOAClient` reads a hardcoded Windows path
  (`c:\pbirs\config1.properties`) and expects a real SSRS/PBIRS server + NTLM credentials,
  which are Windows-only external infra and are not available in this Linux VM.
- To exercise the SDK end to end without real SSRS infra, drive the public API
  (`ServiceFactory` + `ReportingServiceProvider`) against a local mock HTTP endpoint that
  returns SSRS SOAP responses (namespace
  `http://schemas.microsoft.com/sqlserver/reporting/2010/03/01/ReportServer`). This
  validates config parsing → CXF proxy → SOAP marshalling → HTTP transport → response
  unmarshalling.
