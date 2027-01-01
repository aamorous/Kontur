/* Android SDK assembly helper. JDK only at bootstrap; Maven resolves complete
 * published POM graphs and Google's own ManifestMerger2 merges manifests. */
import java.io.*;
import java.lang.reflect.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.security.*;
import java.security.cert.*;
import java.util.*;
import java.util.zip.*;
import java.util.jar.*;
import jdk.security.jarsigner.JarSigner;
import javax.xml.parsers.*;
import javax.xml.transform.*;
import javax.xml.transform.dom.DOMSource;
import javax.xml.transform.stream.StreamResult;
import org.w3c.dom.*;

public final class SdkTool {
    static final String MERGER = "31.8.2";
    static final long FILE_LIMIT = 128L * 1024 * 1024, TOTAL_LIMIT = 512L * 1024 * 1024;
    static final String ANDROID = "http://schemas.android.com/apk/res/android";

    static final class Artifact {
        String part, group, artifact, version, type, classifier, sha;
        Path path;
        long size;

        String coordinate() {
            return group + ":" + artifact + ":" + type + ":" + classifier + ":" + version;
        }

        String key() {
            return part + ":" + coordinate();
        }
    }

    static final class Plan {
        List<String> jars = new ArrayList<>(), resources = new ArrayList<>(), manifests = new ArrayList<>(), packages = new ArrayList<>(), merger = new ArrayList<>();
        List<Map<String, String>> files = new ArrayList<>();
        String directory;

        String json() {
            return "{\"directory\":" + q(directory) + ",\"jars\":" + array(jars) + ",\"resources\":" + array(resources) + ",\"manifests\":" + array(manifests) + ",\"packages\":" + array(packages) + ",\"merger\":" + array(merger) + ",\"files\":" + jsonFiles(files) + "}";
        }
    }

    static String q(String s) {
        StringBuilder b = new StringBuilder("\"");
        for (char c : s.toCharArray())
            switch (c) {
            case '\\':
                b.append("\\\\");
                break;
            case '"':
                b.append("\\\"");
                break;
            case '\n':
                b.append("\\n");
                break;
            case '\r':
                b.append("\\r");
                break;
            case '\t':
                b.append("\\t");
                break;
            default:
                if (c < 32)
                    b.append(String.format("\\u%04x", (int)c));
                else
                    b.append(c);
            }
        return b.append('"').toString();
    }

    static String array(List<String> xs) {
        List<String> out = new ArrayList<>();
        for (String x : xs)
            out.add(q(x));
        return "[" + String.join(",", out) + "]";
    }

    static String jsonFiles(List<Map<String, String>> xs) {
        List<String> out = new ArrayList<>();
        for (Map<String, String> x : xs)
            out.add("{\"source\":" + q(x.get("source")) + ",\"name\":" + q(x.get("name")) + "}");
        return "[" + String.join(",", out) + "]";
    }

    static String xml(String s) {
        return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;").replace("'", "&apos;");
    }

    static String sha(Path p) throws Exception {
        MessageDigest d = MessageDigest.getInstance("SHA-256");
        try (InputStream in = Files.newInputStream(p)) {
            byte[] b = new byte[65536];
            for (int n; (n = in.read(b)) != -1;)
                d.update(b, 0, n);
        }
        return HexFormat.of().formatHex(d.digest());
    }

    static String text(Path p) throws Exception {
        return Files.readString(p, StandardCharsets.UTF_8);
    }

    static void write(Path p, String s) throws Exception {
        Files.createDirectories(p.toAbsolutePath().getParent());
        Files.writeString(p, s, StandardCharsets.UTF_8);
    }

    static Path safe(Path root, String name) throws Exception {
        if (name.indexOf('\0') >= 0 || name.indexOf('\\') >= 0 || name.startsWith("/") || name.indexOf(':') >= 0)
            throw new IOException("unsafe SDK archive entry: " + name);
        Path p = root.resolve(name).normalize();
        if (!p.startsWith(root) || Arrays.asList(name.split("/")).contains(".."))
            throw new IOException("SDK archive entry escapes destination: " + name);
        return p;
    }

    static Document parse(Path p) throws Exception {
        DocumentBuilderFactory f = DocumentBuilderFactory.newInstance();
        f.setNamespaceAware(true);
        f.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true);
        f.setFeature("http://xml.org/sax/features/external-general-entities", false);
        f.setFeature("http://xml.org/sax/features/external-parameter-entities", false);
        f.setXIncludeAware(false);
        f.setExpandEntityReferences(false);
        var builder = f.newDocumentBuilder();
        builder.setErrorHandler(new org.xml.sax.helpers.DefaultHandler() {@Override public void error(org.xml.sax.SAXParseException e)throws org.xml.sax.SAXException{throw e;}@Override public void fatalError(org.xml.sax.SAXParseException e)throws org.xml.sax.SAXException{throw e;} });
        return builder.parse(p.toFile());
    }

    static void document(Document d, Path path) throws Exception {
        TransformerFactory f = TransformerFactory.newInstance();
        f.setFeature(javax.xml.XMLConstants.FEATURE_SECURE_PROCESSING, true);
        Transformer t = f.newTransformer();
        t.setOutputProperty(OutputKeys.ENCODING, "UTF-8");
        t.setOutputProperty(OutputKeys.INDENT, "yes");
        Files.createDirectories(path.toAbsolutePath().getParent());
        t.transform(new DOMSource(d), new StreamResult(path.toFile()));
    }

    static void metadata(Document d, Element app, String name, String value) {
        Element e = d.createElement("meta-data");
        e.setAttributeNS(ANDROID, "android:name", name);
        e.setAttributeNS(ANDROID, "android:value", value);
        app.appendChild(e);
    }

    static void verifyBundleSignature(Path file, String expected) throws Exception {
        if (!expected.matches("[0-9a-f]{64}"))
            throw new IOException("invalid expected bundle signer SHA-256");
        int payload = 0;
        Set<String> names = new HashSet<>();
        try (JarFile jar = new JarFile(file.toFile(), true)) {
            byte[] buffer = new byte[65536];
            for (JarEntry entry : Collections.list(jar.entries())) {
                safe(file.toAbsolutePath().getParent(), entry.getName());
                if (!names.add(entry.getName()))
                    throw new IOException("duplicate signed bundle entry");
                if (entry.isDirectory())
                    continue;
                try (InputStream in = jar.getInputStream(entry)) {
                    while (in.read(buffer) != -1) {}
                }
                String upper = entry.getName().toUpperCase(Locale.ROOT);
                if (Set.of("META-INF/MANIFEST.MF", "META-INF/KONTUR.SF", "META-INF/KONTUR.RSA", "META-INF/KONTUR.DSA", "META-INF/KONTUR.EC").contains(upper))
                    continue;
                CodeSigner[] signers = entry.getCodeSigners();
                if (signers == null || signers.length != 1)
                    throw new IOException("unsigned or ambiguously signed bundle payload: " + entry.getName());
                byte[] cert = signers[0].getSignerCertPath().getCertificates().get(0).getEncoded();
                String actual = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(cert));
                if (!actual.equals(expected))
                    throw new IOException("bundle signing certificate mismatch");
                payload++;
            }
            Manifest manifest = jar.getManifest();
            if (manifest == null)
                throw new IOException("bundle signature manifest missing");
            for (var section : manifest.getEntries().entrySet()) {
                boolean digested = section.getValue().keySet().stream().anyMatch(key -> key.toString().toUpperCase(Locale.ROOT).endsWith("-DIGEST"));
                if (digested && !names.contains(section.getKey()))
                    throw new IOException("signed bundle payload was removed: " + section.getKey());
            }
        }
        if (payload == 0)
            throw new IOException("bundle contains no signed payload");
    }

    static void signBundle(String[] args) throws Exception {
        if (args.length != 4 && args.length != 5)
            throw new IOException("sign-bundle INPUT OUTPUT KEYSTORE EXPECTED_SHA256 [ALIAS]");
        String selectedAlias = args.length == 5 ? args[4] : "";
        String store = System.getenv("KONTUR_ANDROID_KEYSTORE_PASSWORD"), key = System.getenv("KONTUR_ANDROID_KEY_PASSWORD");
        if (store == null || key == null)
            throw new IOException("Android signing passwords must be provided through the configured environment variables");
        Path input = Path.of(args[0]), output = Path.of(args[1]);
        if (input.toAbsolutePath().normalize().equals(output.toAbsolutePath().normalize()))
            throw new IOException("unsigned and signed bundle paths must differ");
        char[] storePassword = store.toCharArray(), keyPassword = key.toCharArray();
        Path pending = output.resolveSibling(output.getFileName() + ".signing");
        try {
            KeyStore keys = KeyStore.getInstance(Path.of(args[2]).toFile(), storePassword);
            KeyStore.PrivateKeyEntry entry = null;
            for (String alias : Collections.list(keys.aliases()))
                if ((selectedAlias.isEmpty() || alias.equalsIgnoreCase(selectedAlias)) &&
                        keys.entryInstanceOf(alias, KeyStore.PrivateKeyEntry.class)) {
                    if (entry != null)
                        throw new IOException("Android keystore must contain exactly one private signing key");
                    entry = (KeyStore.PrivateKeyEntry)keys.getEntry(alias, new KeyStore.PasswordProtection(keyPassword));
                }
            if (entry == null)
                throw new IOException("Android keystore contains no private signing key");
            JarSigner signer = new JarSigner.Builder(entry).digestAlgorithm("SHA-256").signerName("KONTUR").build();
            Files.createDirectories(output.toAbsolutePath().getParent());
            try (ZipFile source = new ZipFile(input.toFile()); OutputStream target = Files.newOutputStream(pending)) {
                signer.sign(source, target);
            }
            verifyBundleSignature(pending, args[3]);
            Files.move(pending, output, StandardCopyOption.REPLACE_EXISTING);
        } finally {
            Arrays.fill(storePassword, '\0');
            Arrays.fill(keyPassword, '\0');
            Files.deleteIfExists(pending);
        }
    }

    static List<Element> overlayElements(Element parent) throws IOException {
        List<Element> result = new ArrayList<>();
        for (Node child = parent.getFirstChild(); child != null; child = child.getNextSibling()) {
            if (child instanceof Element element) {
                if (element.getNamespaceURI() != null)
                    throw new IOException("manifest overlay elements must use Android manifest names");
                result.add(element);
            } else if (child.getNodeType() != Node.COMMENT_NODE &&
                       !(child.getNodeType() == Node.TEXT_NODE && child.getTextContent().isBlank()))
                throw new IOException("unexpected manifest overlay content");
        }
        return result;
    }

    static void overlayAttributes(Element element, String applicationId, Element app) throws IOException {
        NamedNodeMap attributes = element.getAttributes();
        for (int i = 0; i < attributes.getLength(); i++) {
            Node attribute = attributes.item(i);
            if (javax.xml.XMLConstants.XMLNS_ATTRIBUTE_NS_URI.equals(attribute.getNamespaceURI()))
                continue;
            if (element.getTagName().equals("manifest") && attribute.getNodeName().equals("package") &&
                attribute.getNodeValue().equals(applicationId))
                continue;
            String name = attribute.getLocalName();
            if (app != null && ANDROID.equals(attribute.getNamespaceURI()) && !app.hasAttributeNS(ANDROID, name) &&
                ((Set.of("networkSecurityConfig", "fullBackupContent", "dataExtractionRules").contains(name) &&
                  attribute.getNodeValue().matches("@xml/[a-z][a-z0-9_]*")) ||
                 (name.equals("enableOnBackInvokedCallback") && attribute.getNodeValue().equals("true")))) {
                app.setAttributeNS(ANDROID, "android:" + name, attribute.getNodeValue());
                continue;
            }
            throw new IOException("manifest overlay cannot override " + element.getTagName() + " attributes");
        }
    }

    static void overlayPlaceholders(Element element, String applicationId) throws IOException {
        NamedNodeMap attributes = element.getAttributes();
        for (int i = 0; i < attributes.getLength(); i++) {
            Node attribute = attributes.item(i);
            if ("http://schemas.android.com/tools".equals(attribute.getNamespaceURI()))
                throw new IOException("manifest overlay does not accept tools merge directives");
            attribute.setNodeValue(attribute.getNodeValue().replace("${applicationId}", applicationId));
            if (attribute.getNodeValue().contains("${"))
                throw new IOException("unknown manifest overlay placeholder");
        }
        for (Element child : overlayElements(element))
            overlayPlaceholders(child, applicationId);
    }

    static String overlayKey(Element element, String applicationId) {
        String name = element.getAttributeNS(ANDROID, "name");
        if (Set.of("activity", "activity-alias", "service", "receiver", "provider").contains(element.getTagName())) {
            if (name.startsWith("."))
                name = applicationId + name;
            else if (!name.isEmpty() && !name.contains("."))
                name = applicationId + "." + name;
        }
        return name.isEmpty() ? "" : element.getTagName() + ":" + name;
    }

    static boolean overlayPermission(Element permission) throws IOException {
        if (!overlayElements(permission).isEmpty() ||
            !permission.getAttributeNS(ANDROID, "name").matches("[a-zA-Z][a-zA-Z0-9_.]*"))
            return false;
        NamedNodeMap attrs = permission.getAttributes();
        for (int i = 0; i < attrs.getLength(); ++i) {
            Node attr = attrs.item(i);
            if (javax.xml.XMLConstants.XMLNS_ATTRIBUTE_NS_URI.equals(attr.getNamespaceURI())) continue;
            if (!ANDROID.equals(attr.getNamespaceURI()) ||
                !(attr.getLocalName().equals("name") ||
                  attr.getLocalName().equals("maxSdkVersion") && attr.getNodeValue().matches("[1-9][0-9]{0,2}")))
                return false;
        }
        return true;
    }

    // Allow just this additive attribute on the generated launch activity.
    // A second activity record would bypass the duplicate-component check.
    static boolean overlayRecents(Element extra, Element launcher, String applicationId) throws IOException {
        if (launcher == null || !extra.getTagName().equals("activity") ||
                !overlayKey(launcher, applicationId).equals(overlayKey(extra, applicationId)) ||
                launcher.hasAttributeNS(ANDROID, "excludeFromRecents") ||
                !extra.getAttributeNS(ANDROID, "excludeFromRecents").equals("true") ||
                !overlayElements(extra).isEmpty()) return false;
        NamedNodeMap attrs = extra.getAttributes();
        for (int i = 0; i < attrs.getLength(); ++i) {
            Node attr = attrs.item(i);
            if (javax.xml.XMLConstants.XMLNS_ATTRIBUTE_NS_URI.equals(attr.getNamespaceURI())) continue;
            if (!ANDROID.equals(attr.getNamespaceURI()) ||
                    !Set.of("name", "excludeFromRecents").contains(attr.getLocalName())) return false;
        }
        launcher.setAttributeNS(ANDROID, "android:excludeFromRecents", "true");
        return true;
    }

    // Add project-owned components/queries without changing generated settings.
    // This JDK-only operation does not require Maven or the billing SDK merger.
    static void overlay(String[] args) throws Exception {
        if (args.length != 4)
            throw new IOException("overlay INPUT EXTRAS OUTPUT APPLICATION_ID");
        Document base = parse(Path.of(args[0])), extras = parse(Path.of(args[1]));
        Element root = base.getDocumentElement(), additions = extras.getDocumentElement();
        String applicationId = args[3];
        if (!root.getTagName().equals("manifest") || !additions.getTagName().equals("manifest") ||
            additions.getNamespaceURI() != null || !root.getAttribute("package").equals(applicationId))
            throw new IOException("manifest overlay requires matching Android manifest roots");
        overlayPlaceholders(additions, applicationId);
        overlayAttributes(additions, applicationId, null);
        Element app = (Element)base.getElementsByTagName("application").item(0);
        if (app == null)
            throw new IOException("no application in generated manifest");
        Element launcher = (Element)app.getElementsByTagName("activity").item(0);
        Set<String> keys = new HashSet<>(), roots = new HashSet<>(), permissions = new HashSet<>();
        for (Element child : overlayElements(app))
            keys.add(overlayKey(child, applicationId));
        for (Element child : overlayElements(root)) {
            if (!child.getTagName().equals("application")) roots.add(child.getTagName());
            if (child.getTagName().equals("uses-permission")) permissions.add(overlayKey(child, applicationId));
        }
        boolean applicationSeen = false;
        for (Element child : overlayElements(additions)) {
            String tag = child.getTagName();
            if (tag.equals("uses-permission")) {
                if (!overlayPermission(child) || !permissions.add(overlayKey(child, applicationId)))
                    throw new IOException("invalid or duplicate manifest overlay permission");
                root.insertBefore(base.importNode(child, true), app);
            } else if (tag.equals("queries")) {
                overlayAttributes(child, applicationId, null);
                if (!roots.add(tag))
                    throw new IOException("manifest overlay conflicts with generated queries");
                for (Element query : overlayElements(child))
                    if (!Set.of("package", "provider", "intent").contains(query.getTagName()))
                        throw new IOException("unsupported manifest overlay query");
                root.appendChild(base.importNode(child, true));
            } else if (tag.equals("application") && !applicationSeen) {
                applicationSeen = true;
                overlayAttributes(child, applicationId, app);
                for (Element component : overlayElements(child)) {
                    if (!Set.of("activity", "activity-alias", "service", "receiver", "provider", "meta-data", "uses-library", "property").contains(component.getTagName()))
                        throw new IOException("unsupported manifest overlay application element");
                    String key = overlayKey(component, applicationId);
                    if (overlayRecents(component, launcher, applicationId)) continue;
                    if (key.isEmpty() || !keys.add(key))
                        throw new IOException("manifest overlay conflicts with generated component: " + key);
                    app.appendChild(base.importNode(component, true));
                }
            } else
                throw new IOException("manifest overlay accepts permissions, queries and one application block");
        }
        document(base, Path.of(args[2]));
    }

    static void augment(Path input, Path output, String store, String appId, String scheme) throws Exception {
        Document d = parse(input);
        Element app = (Element)d.getElementsByTagName("application").item(0);
        if (app == null)
            throw new IOException("no application in game manifest");
        if (store.equals("rustore")) {
            metadata(d, app, "console_app_id_value", "@string/kontur_rustore_app_id");
            metadata(d, app, "sdk_pay_scheme_value", "@string/kontur_rustore_scheme");
            Path resources = output.getParent().resolve("config-res/values/kontur_store.xml");
            write(resources, "<resources><string name=\"kontur_rustore_app_id\" translatable=\"false\">" + xml(appId) + "</string><string name=\"kontur_rustore_scheme\" translatable=\"false\">" + xml(scheme) + "</string></resources>");
            Element activity = (Element)d.getElementsByTagName("activity").item(0);
            if (activity == null)
                throw new IOException("no game activity for RuStore deeplink");
            activity.setAttributeNS(ANDROID, "android:launchMode", "singleTask");
            Element filter = d.createElement("intent-filter");
            activity.appendChild(filter);
            for (String[] item : new String[][] {{"action", "android.intent.action.VIEW"}, {"category", "android.intent.category.DEFAULT"}, {"category", "android.intent.category.BROWSABLE"}}) {
                Element e = d.createElement(item[0]);
                e.setAttributeNS(ANDROID, "android:name", item[1]);
                filter.appendChild(e);
            }
            Element data = d.createElement("data");
            data.setAttributeNS(ANDROID, "android:scheme", scheme);
            filter.appendChild(data);
        } else if (store.equals("huawei"))
            metadata(d, app, "com.huawei.hms.client.appid", "appid=" + appId);
        document(d, output);
    }

    static String inkVersion = "";

    static boolean inkRoot(Artifact a) {
        return !inkVersion.isEmpty() && (
                (a.group.equals("com.google.mlkit") && a.artifact.equals("digital-ink-recognition")) ||
                (a.group.equals("androidx.core") && a.artifact.equals("core")) ||
                (a.group.equals("androidx.annotation") && a.artifact.equals("annotation-experimental")) ||
                (a.group.equals("androidx.startup") && a.artifact.equals("startup-runtime")));
    }
    static String dependencies(String group, String artifact, String version) {
        return "<dependency><groupId>" + xml(group) + "</groupId><artifactId>" + xml(artifact) + "</artifactId><version>" + xml(version) + "</version></dependency>";
    }

    static String management(List<Artifact> locks, String part, List<Artifact> aligned) {
        StringBuilder out = new StringBuilder("<dependencyManagement><dependencies>");
        List<Artifact> entries = new ArrayList<>();
        for (Artifact a : locks)
            if (a.part.equals(part))
                entries.add(a);
        for (Artifact a : aligned)
            if (entries.stream().noneMatch(x -> x.group.equals(a.group) && x.artifact.equals(a.artifact) && x.type.equals(a.type)))
                entries.add(a);
        for (Artifact a : entries)
            out.append("<dependency><groupId>").append(xml(a.group)).append("</groupId><artifactId>").append(xml(a.artifact)).append("</artifactId><version>").append(xml(a.version)).append("</version><type>").append(xml(a.type)).append("</type>").append(a.classifier.isEmpty() ? "" : "<classifier>" + xml(a.classifier) + "</classifier>").append("</dependency>");
        return out.append("</dependencies></dependencyManagement>").toString();
    }

    static void pom(Path folder, String group, String artifact, String version, List<Artifact> locks, String part, List<Artifact> android, List<Artifact> aligned) throws Exception {
        String type = part.equals("sdk") ? "<type>aar</type>" : "";
        String exclusions = "";
        if (!android.isEmpty()) {
            StringBuilder b = new StringBuilder("<exclusions>");
            for (Artifact a : android)
                b.append("<exclusion><groupId>").append(xml(a.group)).append("</groupId><artifactId>").append(xml(a.artifact)).append("</artifactId></exclusion>");
            exclusions = b.append("</exclusions>").toString();
        }
        // Resolve optional Android SDKs in the same graph as billing.
        String roots = group.isEmpty() ? "" : dependencies(group, artifact, version);
        if (part.equals("sdk") && !inkVersion.isEmpty()) {
            // WorkManager selects 1.0.0 by Maven proximity, but Lifecycle 2.4 requires eager startup.
            roots += dependencies("com.google.mlkit", "digital-ink-recognition", inkVersion)
                    + dependencies("androidx.startup", "startup-runtime", "1.1.1")
                    + dependencies("androidx.core", "core", "1.8.0")
                    + dependencies("androidx.annotation", "annotation-experimental", "1.3.0");
        }
        String dep = roots.replace("</dependency>", type + exclusions + "</dependency>");
        // Use the runtime required by Activity and coroutines, not the older transitive stdlib.
        if (part.equals("sdk") && !inkVersion.isEmpty())
            dep += dependencies("org.jetbrains.kotlin", "kotlin-stdlib", "1.7.20")
                    + dependencies("androidx.annotation", "annotation", "1.5.0");
        for (Artifact a : android)
            if (!a.group.equals(group) || !a.artifact.equals(artifact))
                dep += dependencies(a.group, a.artifact, a.version).replace("</dependency>", "<type>aar</type>" + exclusions + "</dependency>");
        write(folder.resolve("pom.xml"), "<project xmlns=\"http://maven.apache.org/POM/4.0.0\"><modelVersion>4.0.0</modelVersion><groupId>engine.kontur.build</groupId><artifactId>store-" + part + "</artifactId><version>1</version>" + management(locks, part, aligned) + "<repositories><repository><id>google</id><url>https://dl.google.com/dl/android/maven2</url></repository><repository><id>central</id><url>https://repo.maven.apache.org/maven2</url></repository><repository><id>rustore</id><url>https://nexus-external.rustore.ru/repository/maven-rustore-exposed</url></repository><repository><id>huawei</id><url>https://developer.huawei.com/repo</url></repository></repositories><dependencies>" + dep + "</dependencies></project>");
    }

    static String settings(Path workspace) throws Exception {
        StringBuilder out = new StringBuilder("<settings xmlns=\"http://maven.apache.org/SETTINGS/1.2.0\"><proxies>");
        for (String protocol : List.of("https", "http")) {
            String value = System.getenv(protocol.toUpperCase(Locale.ROOT) + "_PROXY");
            if (value == null || value.isBlank())
                continue;
            URI uri = URI.create(value);
            if (uri.getHost() == null)
                throw new IOException("invalid " + protocol.toUpperCase(Locale.ROOT) + "_PROXY");
            int port = uri.getPort() < 0 ? 80 : uri.getPort();
            String auth = "";
            if (uri.getUserInfo() != null) {
                String[] pair = uri.getUserInfo().split(":", 2);
                auth = "<username>" + xml(pair[0]) + "</username><password>" + xml(pair.length > 1 ? pair[1] : "") + "</password>";
            }
            out.append("<proxy><id>kontur-").append(protocol).append("</id><active>true</active><protocol>").append(protocol).append("</protocol><host>").append(xml(uri.getHost())).append("</host><port>").append(port).append("</port>").append(auth).append("<nonProxyHosts>localhost|127.*|[::1]</nonProxyHosts></proxy>");
        }
        out.append("</proxies></settings>");
        Path path = workspace.resolve("maven-settings.xml");
        write(path, out.toString());
        return path.toString();
    }

    static Path trustStore(Path workspace) throws Exception {
        String override = System.getenv("KONTUR_JAVA_TRUSTSTORE");
        if (override != null && !override.isBlank())
            return Path.of(override);
        String certificates = System.getenv("SSL_CERT_FILE");
        if (certificates == null || certificates.isBlank() || !Files.isRegularFile(Path.of(certificates)))
            return null;
        Path path = workspace.resolve("maven-trust.p12");
        if (Files.isRegularFile(path))
            return path;
        KeyStore key = KeyStore.getInstance(KeyStore.getDefaultType());
        Path defaults = Path.of(System.getProperty("java.home"), "lib", "security", "cacerts");
        try (InputStream in = Files.newInputStream(defaults)) {
            key.load(in, "changeit".toCharArray());
        }
        try (InputStream in = Files.newInputStream(Path.of(certificates))) {
            int i = 0;
            for (java.security.cert.Certificate cert : CertificateFactory.getInstance("X.509").generateCertificates(in))
                key.setCertificateEntry("kontur-ca-" + (i++), cert);
        }
        try (OutputStream out = Files.newOutputStream(path)) {
            key.store(out, "changeit".toCharArray());
        }
        return path;
    }

    static String redact(String s) {
        for (String protocol : List.of("HTTPS_PROXY", "HTTP_PROXY"))
            try {
                String x = System.getenv(protocol);
                if (x != null) {
                    URI uri = URI.create(x);
                    if (uri.getUserInfo() != null) {
                        s = s.replace(uri.getUserInfo(), "[redacted]");
                        String[] p = uri.getUserInfo().split(":", 2);
                        if (p.length == 2 && !p[1].isEmpty())
                            s = s.replace(p[1], "[redacted]");
                    }
                }
            } catch (Exception ignored) {
            }
        return s;
    }

    static void resolve(Path maven, Path workspace, Path project, String settings, Path repository) throws Exception {
        Path boot;
        try (var stream = Files.list(maven.resolve("boot"))) {
            boot = stream.filter(p -> p.getFileName().toString().startsWith("plexus-classworlds-") && p.toString().endsWith(".jar")).findFirst().orElseThrow();
        }
        String java = Path.of(System.getProperty("java.home"), "bin", System.getProperty("os.name").startsWith("Windows") ? "java.exe" : "java").toString();
        List<String> command = new ArrayList<>(List.of(java, "-Dmaven.home=" + maven, "-Dclassworlds.conf=" + maven.resolve("bin/m2.conf"), "-Dmaven.multiModuleProjectDirectory=" + project));
        Path trust = trustStore(workspace);
        if (trust != null) {
            command.add("-Djavax.net.ssl.trustStore=" + trust);
            command.add("-Djavax.net.ssl.trustStorePassword=" + System.getenv().getOrDefault("KONTUR_JAVA_TRUSTSTORE_PASSWORD", "changeit"));
        }
        command.addAll(List.of("-cp", boot.toString(), "org.codehaus.plexus.classworlds.launcher.Launcher", "-B", "-ntp", "-s", settings, "-Dmaven.repo.local=" + repository, "-f", project.resolve("pom.xml").toString(), "org.apache.maven.plugins:maven-dependency-plugin:3.8.1:copy-dependencies", "-DincludeScope=runtime", "-Dmdep.useRepositoryLayout=true", "-DoutputDirectory=" + project.resolve("dependencies")));
        Path log = project.resolve("resolve.log");
        Files.createDirectories(project);
        System.out.println("store SDK: resolving " + project.getFileName() + " with Maven (log: " + log + ")");
        int status = new ProcessBuilder(command).redirectErrorStream(true).redirectOutput(log.toFile()).start().waitFor();
        if (status != 0) {
            String message = redact(text(log));
            throw new IOException("Maven dependency resolution failed: " + message.substring(Math.max(0, message.length() - 12000)));
        }
    }

    // Some Android publishers omit <type>aar</type> from their POMs and rely
    // on Gradle module metadata. Preserve Maven's chosen versions/graph, but
    // promote those entries to explicit AAR roots after verifying packaging
    // in the publisher's cached POM. Do not rewrite or trust guessed binaries.
    static void resolveAndroid(Path maven, Path workspace, Path project, String settings, Path repository, String group, String artifact, String version, List<Artifact> locks) throws Exception {
        List<Artifact> android = new ArrayList<>(), aligned = new ArrayList<>();
        Set<String> seen = new HashSet<>();
        for (Artifact a : locks)
            if (a.part.equals("sdk") && a.type.equals("aar") && !inkRoot(a) && (!a.group.equals(group) || !a.artifact.equals(artifact))) {
                android.add(a);
                seen.add(a.group + ":" + a.artifact);
            }
        for (int attempt = 0; attempt < 16; attempt++) {
            pom(project, group, artifact, version, locks, "sdk", android, aligned);
            clear(project.resolve("dependencies"));
            try {
                resolve(maven, workspace, project, settings, repository);
                // Multiplatform POMs redirect to their JVM implementation. Maven's
                // nearest-wins rule can otherwise retain an older implementation
                // from a sibling dependency while downloading newer metadata.
                List<Artifact> resolved = artifacts(project, "sdk");
                int promoted = 0;
                for (Artifact a : resolved)
                    if (a.type.equals("jar")) {
                        Path publisher = repository.resolve(a.group.replace('.', '/')).resolve(a.artifact).resolve(a.version).resolve(a.artifact + "-" + a.version + ".pom");
                        if (!Files.isRegularFile(publisher))
                            continue;
                        Document published = parse(publisher);
                        Element root = published.getDocumentElement();
                        String packaging = "";
                        for (Node n = root.getFirstChild(); n != null; n = n.getNextSibling())
                            if (n instanceof Element && "packaging".equals(n.getLocalName()))
                                packaging = n.getTextContent().trim();
                        if (!packaging.equals("pom"))
                            continue;
                        NodeList deps = published.getElementsByTagName("dependency");
                        for (int i = 0; i < deps.getLength(); i++) {
                            Element dependency = (Element)deps.item(i);
                            String g = "", id = "", v = "";
                            for (Node n = dependency.getFirstChild(); n != null; n = n.getNextSibling())
                                if (n instanceof Element)
                                    switch (n.getLocalName()) {
                                    case "groupId":
                                        g = n.getTextContent().trim();
                                        break;
                                    case "artifactId":
                                        id = n.getTextContent().trim();
                                        break;
                                    case "version":
                                        v = n.getTextContent().trim();
                                        break;
                                    }
                            if (!g.equals(a.group) || !id.equals(a.artifact + "-jvm") || v.isEmpty() || v.contains("$"))
                                continue;
                            for (Artifact runtime : resolved)
                                if (runtime.group.equals(g) && runtime.artifact.equals(id) && compareVersion(maven, v, runtime.version) > 0) {
                                    if (!locks.isEmpty())
                                        throw new IOException("locked JVM implementation is older than its published multiplatform selector: " + runtime.coordinate());
                                    Artifact force = new Artifact();
                                    force.group = g;
                                    force.artifact = id;
                                    force.version = v;
                                    force.type = "jar";
                                    force.classifier = "";
                                    aligned.removeIf(x -> x.group.equals(force.group) && x.artifact.equals(force.artifact) && x.type.equals(force.type));
                                    aligned.add(force);
                                    promoted++;
                                }
                        }
                    }
                if (promoted == 0)
                    return;
                System.out.println("store SDK: aligning " + promoted + " published JVM implementations");
            } catch (IOException failure) {
                String log = text(project.resolve("resolve.log"));
                if (log.contains("Could not resolve version conflict among") && locks.isEmpty()) {
                    Map<String, String> versions = new TreeMap<>();
                    java.util.regex.Matcher conflicts = java.util.regex.Pattern.compile("([A-Za-z0-9_.-]+):([A-Za-z0-9_.-]+):(aar|jar):(\\[[A-Za-z0-9_.+-]+,[A-Za-z0-9_.+-]+\\]|[A-Za-z0-9_.+-]+)").matcher(log);
                    while (conflicts.find()) {
                        String v = conflicts.group(4), key = conflicts.group(1) + ":" + conflicts.group(2);
                        if (v.startsWith("[")) {
                            String[] range = v.substring(1, v.length() - 1).split(",");
                            if (range.length != 2 || !range[0].equals(range[1]))
                                continue;
                            v = range[0];
                        }
                        if (!versions.containsKey(key) || compareVersion(maven, v, versions.get(key)) > 0)
                            versions.put(key, v);
                    }
                    int changed = 0;
                    for (var item : versions.entrySet())
                        for (String type : List.of("aar", "jar")) {
                            String[] key = item.getKey().split(":");
                            Artifact previous = aligned.stream().filter(a -> a.group.equals(key[0]) && a.artifact.equals(key[1]) && a.type.equals(type)).findFirst().orElse(null);
                            if (previous != null && compareVersion(maven, item.getValue(), previous.version) <= 0)
                                continue;
                            if (previous != null)
                                aligned.remove(previous);
                            Artifact a = new Artifact();
                            a.group = key[0];
                            a.artifact = key[1];
                            a.version = item.getValue();
                            a.type = type;
                            a.classifier = "";
                            aligned.add(a);
                            changed++;
                            for (Artifact promoted : android)
                                if (promoted.group.equals(a.group) && promoted.artifact.equals(a.artifact))
                                    promoted.version = a.version;
                        }
                    if (changed > 0) {
                        System.out.println("store SDK: aligning Android version selectors (" + changed + " artifact types)");
                        continue;
                    }
                }
                java.util.regex.Matcher matches = java.util.regex.Pattern.compile("dependency: ([A-Za-z0-9_.-]+):([A-Za-z0-9_.-]+):jar:([A-Za-z0-9_.-]+) ").matcher(log);
                int added = 0;
                while (matches.find()) {
                    String g = matches.group(1), a = matches.group(2), v = matches.group(3), key = g + ":" + a;
                    Path published = repository.resolve(g.replace('.', '/')).resolve(a).resolve(v).resolve(a + "-" + v + ".pom");
                    if (seen.contains(key) || !Files.isRegularFile(published))
                        continue;
                    Document d = parse(published);
                    Element root = d.getDocumentElement();
                    String packaging = "";
                    for (Node n = root.getFirstChild(); n != null; n = n.getNextSibling())
                        if (n instanceof Element && "packaging".equals(n.getLocalName()))
                            packaging = n.getTextContent().trim();
                    if (!packaging.equals("aar"))
                        continue;
                    Artifact typed = new Artifact();
                    typed.group = g;
                    typed.artifact = a;
                    typed.version = v;
                    typed.type = "aar";
                    typed.classifier = "";
                    android.add(typed);
                    seen.add(key);
                    added++;
                }
                if (added == 0)
                    throw failure;
                System.out.println("store SDK: using published AAR packaging for " + added + " Android dependencies");
            }
        }
        throw new IOException("Android dependency packaging did not converge");
    }

    static int compareVersion(Path maven, String first, String second) throws Exception {
        Path library;
        try (var files = Files.list(maven.resolve("lib"))) {
            library = files.filter(p -> p.getFileName().toString().startsWith("maven-artifact-") && p.toString().endsWith(".jar")).findFirst().orElseThrow();
        }
        try (URLClassLoader loader = new URLClassLoader(new URL[] {library.toUri().toURL()})) {
            Class<?> comparable = loader.loadClass("org.apache.maven.artifact.versioning.ComparableVersion");
            Object a = comparable.getConstructor(String.class).newInstance(first), b = comparable.getConstructor(String.class).newInstance(second);
            return (Integer)comparable.getMethod("compareTo", comparable).invoke(a, b);
        }
    }

    static List<Artifact> artifacts(Path project, String part) throws Exception {
        Path base = project.resolve("dependencies");
        List<Artifact> out = new ArrayList<>();
        try (var files = Files.walk(base)) {
            for (Path path : files.filter(Files::isRegularFile).sorted().toList()) {
                String ext = path.toString().endsWith(".aar") ? "aar" : path.toString().endsWith(".jar") ? "jar"
                                                                                                         : "";
                if (ext.isEmpty())
                    continue;
                Path relative = base.relativize(path);
                int n = relative.getNameCount();
                if (n < 4)
                    throw new IOException("Maven dependency did not use repository layout: " + relative);
                Artifact a = new Artifact();
                a.part = part;
                a.path = path;
                a.type = ext;
                a.artifact = relative.getName(n - 3).toString();
                a.version = relative.getName(n - 2).toString();
                List<String> group = new ArrayList<>();
                for (int i = 0; i < n - 3; i++)
                    group.add(relative.getName(i).toString());
                a.group = String.join(".", group);
                String prefix = a.artifact + "-" + a.version;
                String file = relative.getFileName().toString();
                if (!file.startsWith(prefix) || !file.endsWith("." + ext))
                    throw new IOException("invalid Maven artifact filename: " + relative);
                a.classifier = file.substring(prefix.length(), file.length() - ext.length() - 1);
                if (a.classifier.startsWith("-"))
                    a.classifier = a.classifier.substring(1);
                a.size = Files.size(path);
                a.sha = sha(path);
                out.add(a);
            }
        }
        return out;
    }

    static List<Artifact> lock(Path path, String config, boolean update) throws Exception {
        List<Artifact> out = new ArrayList<>();
        Set<String> seen = new HashSet<>();
        if (!Files.exists(path) || update)
            return out;
        List<String> lines = Files.readAllLines(path, StandardCharsets.UTF_8);
        if (lines.size() < 3 || !lines.get(0).equals("kontur-store-sdk-v1") || !lines.get(1).equals(config))
            throw new IOException("store SDK configuration differs from " + path + "; explicitly update the SDK lock");
        for (int i = 2; i < lines.size(); i++) {
            if (lines.get(i).isBlank())
                continue;
            String[] p = lines.get(i).split("\\t", -1);
            if (p.length != 4)
                throw new IOException("invalid store SDK lock line " + (i + 1));
            String[] c = p[1].split(":", -1);
            if (c.length != 5 || !p[2].matches("[0-9a-f]{64}"))
                throw new IOException("invalid store SDK lock entry");
            Artifact a = new Artifact();
            a.part = p[0];
            a.group = c[0];
            a.artifact = c[1];
            a.type = c[2];
            a.classifier = c[3];
            a.version = c[4];
            a.sha = p[2];
            a.size = Long.parseLong(p[3]);
            if (!Set.of("sdk", "merger").contains(a.part) || !Set.of("aar", "jar").contains(a.type) || a.size < 0 || !seen.add(a.key()))
                throw new IOException("invalid or duplicate store SDK lock entry");
            for (String segment : List.of(a.group, a.artifact, a.version))
                if (!segment.matches("[A-Za-z0-9_.+-]+"))
                    throw new IOException("invalid store SDK lock coordinate");
            if (!a.classifier.matches("[A-Za-z0-9_.+-]*"))
                throw new IOException("invalid store SDK lock classifier");
            out.add(a);
        }
        return out;
    }

    static void verifyLock(Path path, List<Artifact> expected, List<Artifact> actual) throws Exception {
        Map<String, Artifact> wanted = new TreeMap<>();
        for (Artifact a : expected)
            wanted.put(a.key(), a);
        Map<String, Artifact> got = new TreeMap<>();
        for (Artifact a : actual)
            got.put(a.key(), a);
        if (!expected.isEmpty()) {
            if (!wanted.keySet().equals(got.keySet()))
                throw new IOException("resolved store SDK graph differs from lock " + path);
            for (String key : wanted.keySet())
                if (!wanted.get(key).sha.equals(got.get(key).sha) || wanted.get(key).size != got.get(key).size)
                    throw new IOException("store SDK checksum mismatch: " + key);
        }
    }

    static void checkLock(Path path, String config, List<Artifact> expected, List<Artifact> actual) throws Exception {
        Map<String, Artifact> wanted = new TreeMap<>();
        for (Artifact a : expected)
            wanted.put(a.key(), a);
        Map<String, Artifact> got = new TreeMap<>();
        for (Artifact a : actual)
            got.put(a.key(), a);
        verifyLock(path, expected, actual);
        StringBuilder content = new StringBuilder("kontur-store-sdk-v1\n" + config + "\n");
        for (Artifact a : got.values())
            content.append(a.part).append('\t').append(a.coordinate()).append('\t').append(a.sha).append('\t').append(a.size).append('\n');
        if (Files.isRegularFile(path) && text(path).equals(content.toString()))
            return;
        Path pending = path.resolveSibling(path.getFileName() + "." + ProcessHandle.current().pid() + ".next");
        write(pending, content.toString());
        try {
            Files.move(pending, path, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
        } catch (AtomicMoveNotSupportedException e) {
            Files.move(pending, path, StandardCopyOption.REPLACE_EXISTING);
        }
    }

    static void clear(Path folder) throws Exception {
        if (Files.exists(folder, LinkOption.NOFOLLOW_LINKS)) {
            Files.walkFileTree(folder, new SimpleFileVisitor<Path>() {
                @Override
                public FileVisitResult visitFile(Path p, java.nio.file.attribute.BasicFileAttributes a) throws IOException {
                    Files.delete(p);
                    return FileVisitResult.CONTINUE;
                }
                @Override
                public FileVisitResult postVisitDirectory(Path p, IOException e) throws IOException {
                    if (e != null)
                        throw e;
                    Files.delete(p);
                    return FileVisitResult.CONTINUE;
                }
            });
        }
    }

    static void extract(Path zip, Path folder) throws Exception {
        clear(folder);
        Files.createDirectories(folder);
        Set<Path> seen = new HashSet<>();
        long total = 0;
        try (ZipFile z = new ZipFile(zip.toFile())) {
            for (ZipEntry e : Collections.list(z.entries())) {
                Path out = safe(folder, e.getName());
                if (!seen.add(out))
                    throw new IOException("duplicate SDK archive path: " + e.getName());
                if (e.isDirectory()) {
                    Files.createDirectories(out);
                    continue;
                }
                if (e.getSize() < 0 || e.getSize() > FILE_LIMIT || (total += e.getSize()) > TOTAL_LIMIT)
                    throw new IOException("SDK archive exceeds extraction limit: " + zip);
                Files.createDirectories(out.getParent());
                try (InputStream in = z.getInputStream(e); OutputStream to = Files.newOutputStream(out)) {
                    byte[] b = new byte[65536];
                    long n = 0;
                    for (int k; (k = in.read(b)) != -1;) {
                        n += k;
                        if (n > FILE_LIMIT)
                            throw new IOException("SDK archive entry exceeds limit");
                        to.write(b, 0, k);
                    }
                }
            }
        }
    }

    static boolean kotlinPart(Artifact a, List<Artifact> all) {
        if (a.group.equals("org.jetbrains.kotlinx") && a.artifact.equals("kotlinx-coroutines-core"))
            for (Artifact b : all)
                if (b.part.equals("sdk") && b.group.equals(a.group) && b.artifact.equals(a.artifact + "-jvm"))
                    return true;
        if (!a.group.equals("org.jetbrains.kotlin") || !Set.of("kotlin-stdlib-jdk7", "kotlin-stdlib-jdk8", "kotlin-stdlib-common").contains(a.artifact))
            return false;
        for (Artifact b : all)
            if (b.part.equals("sdk") && b.group.equals(a.group) && b.artifact.equals("kotlin-stdlib")) {
                String[] v = b.version.split("\\.");
                try {
                    return Integer.parseInt(v[0]) > 1 || (Integer.parseInt(v[0]) == 1 && Integer.parseInt(v[1]) >= 8);
                } catch (Exception ignored) {
                    return false;
                }
            }
        return false;
    }

    static void addFile(Plan plan, Map<String, Path> entries, Path source, String name) throws Exception {
        safe(Path.of("/kontur-sdk-entries"), name);
        Path previous = entries.get(name);
        if (previous != null) {
            if (Arrays.equals(Files.readAllBytes(previous), Files.readAllBytes(source)))
                return;
            throw new IOException("conflicting SDK resource " + name);
        }
        entries.put(name, source);
        plan.files.add(Map.of("source", source.toString(), "name", name));
    }

    static Plan plan(Path workspace, List<Artifact> all, String abi) throws Exception {
        clear(workspace.resolve("unpacked"));
        clear(workspace.resolve("jar-resources"));
        clear(workspace.resolve("services"));
        Plan plan = new Plan();
        plan.directory = workspace.toString();
        Map<String, Path> extras = new TreeMap<>();
        Map<String, TreeSet<String>> services = new TreeMap<>();
        for (Artifact a : all) {
            if (a.part.equals("merger")) {
                if (a.type.equals("jar"))
                    plan.merger.add(a.path.toString());
                continue;
            }
            if (kotlinPart(a, all))
                continue;
            if (a.type.equals("jar")) {
                plan.jars.add(a.path.toString());
                continue;
            }
            Path folder = workspace.resolve("unpacked").resolve(a.sha);
            extract(a.path, folder);
            Path manifest = folder.resolve("AndroidManifest.xml");
            if (Files.exists(manifest)) {
                Document d = parse(manifest);
                String pkg = d.getDocumentElement().getAttribute("package");
                if (!pkg.isEmpty()) {
                    if (!pkg.matches("[A-Za-z_][A-Za-z0-9_.]*"))
                        throw new IOException("invalid AAR package " + pkg);
                    if (!plan.packages.contains(pkg))
                        plan.packages.add(pkg);
                }
                plan.manifests.add(manifest.toString());
            }
            if (Files.isDirectory(folder.resolve("res")))
                plan.resources.add(folder.resolve("res").toString());
            try (var files = Files.walk(folder)) {
                for (Path file : files.filter(Files::isRegularFile).sorted().toList()) {
                    String rel = folder.relativize(file).toString().replace(File.separatorChar, '/');
                    if (rel.equals("classes.jar") || (rel.startsWith("libs/") && rel.endsWith(".jar")))
                        plan.jars.add(file.toString());
                    else if (rel.startsWith("assets/"))
                        addFile(plan, extras, file, rel);
                    else if (!rel.startsWith("res/") && (rel.toUpperCase(Locale.ROOT).contains("LICENSE") || rel.toUpperCase(Locale.ROOT).contains("NOTICE")))
                        addFile(plan, extras, file, "assets/store-sdk-licenses/" + a.sha.substring(0, 16) + "/" + rel);
                    else if (rel.startsWith("jni/" + abi + "/") && rel.endsWith(".so")) {
                        byte[] header;
                        try (InputStream input = Files.newInputStream(file)) {
                            header = input.readNBytes(20);
                        }
                        int machine = abi.equals("arm64-v8a") ? 183 : 62;
                        if (header.length < 20 || header[0] != 127 || header[1] != 'E' || header[2] != 'L' || header[3] != 'F' || header[4] != 2 || header[5] != 1 || (header[18] & 255) != machine || header[19] != 0)
                            throw new IOException("SDK native library does not match ABI: " + rel);
                        addFile(plan, extras, file, "lib/" + abi + "/" + file.getFileName());
                    }
                }
            }
        }
        for (String jar : plan.jars)
            try (ZipFile z = new ZipFile(jar)) {
                for (ZipEntry e : Collections.list(z.entries())) {
                    String name = e.getName();
                    safe(workspace.resolve("jar-resources"), name);
                    if (e.isDirectory() || name.endsWith(".class") || name.equals("META-INF/MANIFEST.MF") || name.toUpperCase(Locale.ROOT).matches("META-INF/[^/]+\\.(SF|RSA|DSA|EC)") || name.equals("META-INF/INDEX.LIST") || name.startsWith("META-INF/com.android.tools/proguard/") || name.startsWith("META-INF/proguard/"))
                        continue;
                    if (e.getSize() < 0 || e.getSize() > FILE_LIMIT)
                        throw new IOException("oversized SDK jar resource");
                    byte[] content;
                    try (InputStream in = z.getInputStream(e)) {
                        content = in.readNBytes((int)FILE_LIMIT + 1);
                    }
                    if (content.length > FILE_LIMIT)
                        throw new IOException("oversized SDK jar resource");
                    if (name.startsWith("META-INF/services/")) {
                        TreeSet<String> lines = services.computeIfAbsent(name, k -> new TreeSet<>());
                        for (String line : new String(content, StandardCharsets.UTF_8).split("\\R")) {
                            line = line.replaceFirst("#.*$", "").trim();
                            if (!line.isEmpty())
                                lines.add(line);
                        }
                        continue;
                    }
                    if (name.toUpperCase(Locale.ROOT).contains("LICENSE") || name.toUpperCase(Locale.ROOT).contains("NOTICE"))
                        name = "assets/store-sdk-licenses/" + sha(Path.of(jar)).substring(0, 16) + "/" + name;
                    Path output = safe(workspace.resolve("jar-resources"), name);
                    Files.createDirectories(output.getParent());
                    if (Files.exists(output) && !Arrays.equals(Files.readAllBytes(output), content))
                        throw new IOException("conflicting SDK jar resource " + name);
                    Files.write(output, content);
                    addFile(plan, extras, output, name);
                }
            }
        for (var e : services.entrySet()) {
            Path file = safe(workspace.resolve("services"), e.getKey());
            write(file, String.join("\n", e.getValue()) + "\n");
            addFile(plan, extras, file, e.getKey());
        }
        return plan;
    }

    static void prepare(String[] args) throws Exception {
        if (args.length != 8 && args.length != 9)
            throw new IOException("prepare MAVEN WORK STORE VERSION ABI LOCK UPDATE REPOSITORY [INK_VERSION]");
        Path maven = Path.of(args[0]).toAbsolutePath(), workspace = Path.of(args[1]).toAbsolutePath(), lock = Path.of(args[5]).toAbsolutePath();
        String store = args[2], version = args[3], abi = args[4];
        inkVersion = args.length == 9 ? args[8] : "";
        boolean inkOnly = store.equals("none") && !inkVersion.isEmpty();
        boolean update = Boolean.parseBoolean(args[6]);
        if (!inkVersion.matches("[A-Za-z0-9_.-]*") || (!inkOnly && !Set.of("google", "rustore", "huawei").contains(store)) || !version.matches("[A-Za-z0-9_.-]+") || !Set.of("arm64-v8a", "x86_64").contains(abi))
            throw new IOException("invalid SDK selection");
        Files.createDirectories(workspace);
        String config = store + ":" + version + (inkVersion.isEmpty() ? "" : ";ink:" + inkVersion) + ";manifest-merger:" + MERGER;
        List<Artifact> locks = lock(lock, config, update);
        String settings = settings(workspace);
        String group = inkOnly ? "" : store.equals("google") ? "com.android.billingclient" : store.equals("rustore") ? "ru.rustore.sdk"
                                                                                                      : "com.huawei.hms";
        String artifact = inkOnly ? "" : store.equals("google") ? "billing" : store.equals("rustore") ? "pay"
                                                                                       : "iap";
        Path sdk = workspace.resolve("sdk"), merger = workspace.resolve("merger");
        pom(merger, "com.android.tools.build", "manifest-merger", MERGER, locks, "merger", List.of(), List.of());
        clear(sdk.resolve("dependencies"));
        clear(merger.resolve("dependencies"));
        resolveAndroid(maven, workspace, sdk, settings, Path.of(args[7]), group, artifact, version, locks);
        resolve(maven, workspace, merger, settings, Path.of(args[7]));
        List<Artifact> artifacts = artifacts(sdk, "sdk");
        artifacts.addAll(artifacts(merger, "merger"));
        verifyLock(lock, locks, artifacts);
        Plan plan = plan(workspace, artifacts, abi);
        if (store.equals("rustore")) {
            Path resources = workspace.resolve("config-res");
            Files.createDirectories(resources.resolve("values"));
            plan.resources.add(resources.toString());
        }
        checkLock(lock, config, locks, artifacts);
        write(workspace.resolve("runtime-classpath.txt"), String.join("\n", plan.jars));
        write(workspace.resolve("plan.json"), plan.json());
        write(workspace.resolve("merger-classpath.txt"), String.join(File.pathSeparator, plan.merger));
        System.out.println("store SDK: " + store + " " + version + ", " + plan.jars.size() + " runtime jars, " + plan.resources.size() + " resource directories; checksums locked");
    }

    static void merge(String[] args) throws Exception {
        if (args.length != 8)
            throw new IOException("merge WORK INPUT OUTPUT STORE APP_ID SCHEME APPLICATION_ID LIBRARIES");
        Path work = Path.of(args[0]), input = Path.of(args[1]), output = Path.of(args[2]), augmented = work.resolve("game-with-store.xml");
        augment(input, augmented, args[3], args[4], args[5]);
        List<URL> jars = new ArrayList<>();
        for (String p : text(work.resolve("merger-classpath.txt")).split(java.util.regex.Pattern.quote(File.pathSeparator)))
            if (!p.isBlank())
                jars.add(Path.of(p).toUri().toURL());
        try (URLClassLoader cl = new URLClassLoader(jars.toArray(URL[] ::new), SdkTool.class.getClassLoader())) {
            Class<?> merger = cl.loadClass("com.android.manifmerger.ManifestMerger2"), type = cl.loadClass("com.android.manifmerger.ManifestMerger2$MergeType"), logger = cl.loadClass("com.android.utils.ILogger"), std = cl.loadClass("com.android.utils.StdLogger"), level = cl.loadClass("com.android.utils.StdLogger$Level");
            @SuppressWarnings({"unchecked", "rawtypes"})
            Object warning = Enum.valueOf((Class)level, "WARNING"),
                   application = Enum.valueOf((Class)type, "APPLICATION");
            Object log = std.getConstructor(level).newInstance(warning);
            Object invoker = merger.getMethod("newMerger", File.class, logger, type).invoke(null, augmented.toFile(), log, application);
            Class<?> invokerClass = invoker.getClass();
            List<File> libraries = new ArrayList<>();
            for (String name : Files.readAllLines(Path.of(args[7])))
                if (!name.isBlank())
                    libraries.add(Path.of(name).toFile());
            invoker = invokerClass.getMethod("addLibraryManifests", File[].class).invoke(invoker, (Object)libraries.toArray(File[] ::new));
            Map<String, Object> placeholders = new HashMap<>();
            placeholders.put("applicationId", args[6]);
            placeholders.put("consoleAppIdValue", args[4]);
            placeholders.put("sdkAppScheme", args[5]);
            invoker = invokerClass.getMethod("setPlaceHolderValues", Map.class).invoke(invoker, placeholders);
            Object report = invokerClass.getMethod("merge").invoke(invoker);
            String result = report.getClass().getMethod("getResult").invoke(report).toString();
            if (result.equals("ERROR")) {
                Object records = report.getClass().getMethod("getLoggingRecords").invoke(report);
                throw new IOException("Android manifest merge failed: " + records);
            }
            Class<?> kind = cl.loadClass("com.android.manifmerger.MergingReport$MergedManifestKind");
            @SuppressWarnings({"unchecked", "rawtypes"})
            Object merged = Enum.valueOf((Class)kind, "MERGED");
            String xml = (String)report.getClass().getMethod("getMergedDocument", kind).invoke(report, merged);
            if (xml == null || xml.isBlank())
                throw new IOException("manifest merger produced no document");
            write(output, xml);
        }
    }

    static final class Symbol {
        String form, type, name, value;

        Symbol(String form, String type, String name, String value) {
            this.form = form;
            this.type = type;
            this.name = name;
            this.value = value;
        }

        String key() {
            return type + ":" + name;
        }
    }

    static Map<String, Symbol> javaSymbols(Path path) throws Exception {
        String source = text(path);
        Map<String, Symbol> out = new LinkedHashMap<>();
        java.util.regex.Matcher classes = java.util.regex.Pattern.compile("public static final class ([A-Za-z0-9_]+)\\s*\\{").matcher(source);
        List<String> names = new ArrayList<>();
        List<Integer> starts = new ArrayList<>(), ends = new ArrayList<>();
        while (classes.find()) {
            names.add(classes.group(1));
            starts.add(classes.end());
            ends.add(classes.start());
        }
        for (int i = 0; i < names.size(); i++) {
            String block = source.substring(starts.get(i), i + 1 < names.size() ? ends.get(i + 1) : source.length());
            java.util.regex.Matcher fields = java.util.regex.Pattern.compile("public static final (int(?:\\[\\])?) ([A-Za-z0-9_]+)\\s*=\\s*(.*?);", java.util.regex.Pattern.DOTALL).matcher(block);
            while (fields.find()) {
                Symbol s = new Symbol(fields.group(1), names.get(i), fields.group(2), fields.group(3).trim());
                out.put(s.key(), s);
            }
        }
        return out;
    }

    static Map<String, Symbol> textSymbols(Path path) throws Exception {
        Map<String, Symbol> out = new LinkedHashMap<>();
        if (!Files.isRegularFile(path))
            return out;
        java.util.regex.Pattern syntax = java.util.regex.Pattern.compile("(int(?:\\[\\])?) ([a-z_]+) ([A-Za-z0-9_]+) (.+)");
        for (String line : Files.readAllLines(path)) {
            if (line.isBlank())
                continue;
            var m = syntax.matcher(line.trim());
            if (!m.matches())
                throw new IOException("invalid AAR resource symbol: " + line);
            Symbol s = new Symbol(m.group(1), m.group(2), m.group(3), m.group(4));
            if (out.putIfAbsent(s.key(), s) != null)
                throw new IOException("duplicate AAR resource symbol " + s.key());
        }
        return out;
    }

    static int[] integers(String value) throws Exception {
        value = value.trim();
        if (!value.startsWith("{") || !value.endsWith("}"))
            throw new IOException("invalid styleable resource array");
        value = value.substring(1, value.length() - 1).trim();
        if (value.isEmpty())
            return new int[0];
        String[] parts = value.split(",");
        int[] out = new int[parts.length];
        for (int i = 0; i < parts.length; i++)
            out[i] = Integer.decode(parts[i].trim());
        return out;
    }

    static Symbol linked(Map<String, Symbol> global, Symbol symbol) throws Exception {
        Symbol result = global.get(symbol.key());
        if (result == null || !result.form.equals(symbol.form))
            throw new IOException("linked resource missing for AAR symbol " + symbol.key());
        return result;
    }

    static Symbol styleableOwner(Symbol field, Map<String, Symbol> symbols) {
        Symbol owner = null;
        for (Symbol candidate : symbols.values())
            if (candidate.type.equals("styleable") && candidate.form.equals("int[]") && field.name.startsWith(candidate.name + "_") && (owner == null || candidate.name.length() > owner.name.length()))
                owner = candidate;
        return owner;
    }

    static boolean placeholderStyleable(Symbol array, Map<String, Symbol> symbols) throws Exception {
        int[] value = integers(array.value);
        if (value.length != 1 || value[0] != 0)
            return false;
        int count = 0;
        for (Symbol field : symbols.values())
            if (field.type.equals("styleable") && field.form.equals("int") && styleableOwner(field, symbols) == array) {
                if (Integer.decode(field.value) != 0)
                    return false;
                count++;
            }
        return count > 1;
    }

    static String resourceJava(String pkg, Map<String, Symbol> symbols, Map<String, Symbol> global) throws Exception {
        return resourceJava(pkg, symbols, global, symbols.keySet());
    }

    static String resourceJava(String pkg, Map<String, Symbol> published, Map<String, Symbol> global, Set<String> required) throws Exception {
        Map<String, Symbol> symbols = new LinkedHashMap<>();
        for (Symbol symbol : published.values())
            if (global.containsKey(symbol.key()))
                symbols.put(symbol.key(), symbol);
            else if (required.contains(symbol.key()))
                throw new IOException("SDK code references missing linked resource " + pkg + ":" + symbol.key());
        // Older AARs may publish a transitive R.txt that includes symbols removed
        // by a newer resolved dependency. Omit only unused missing symbols;
        // actual class field references must always resolve.
        for (Symbol array : new ArrayList<>(symbols.values()))
            if (array.type.equals("styleable") && array.form.equals("int[]")) {
                boolean complete = true;
                for (Symbol index : published.values())
                    if (index.type.equals("styleable") && index.form.equals("int") && index.name.startsWith(array.name + "_") && !global.containsKey(index.key()))
                        complete = false;
                if (!complete) {
                    if (required.contains(array.key()))
                        throw new IOException("SDK code references incomplete linked styleable " + pkg + ":" + array.name);
                    symbols.remove(array.key());
                    for (Symbol index : published.values())
                        if (index.type.equals("styleable") && index.name.startsWith(array.name + "_"))
                            symbols.remove(index.key());
                }
            }
        for (String key : required)
            if (!symbols.containsKey(key))
                throw new IOException("SDK code references unpublished resource " + pkg + ":" + key);
        Map<String, List<Symbol>> types = new TreeMap<>();
        for (Symbol symbol : symbols.values())
            types.computeIfAbsent(symbol.type, k -> new ArrayList<>()).add(symbol);
        StringBuilder out = new StringBuilder("// Linked SDK resources; each AAR retains its published styleable order.\npackage " + pkg + ";\npublic final class R {\n");
        for (var type : types.entrySet()) {
            out.append("  public static final class ").append(type.getKey()).append(" {\n");
            for (Symbol symbol : type.getValue()) {
                String value;
                if (symbol.type.equals("styleable") && symbol.form.equals("int[]") && placeholderStyleable(symbol, symbols)) {
                    // Google Play Services publishes value-stripped symbol tables:
                    // arrays are { 0 } and every index is zero. Link those symbols
                    // from aapt2 instead of treating zeros as published positions.
                    value = linked(global, symbol).value;
                } else if (symbol.type.equals("styleable") && symbol.form.equals("int[]")) {
                    int[] original = integers(symbol.value), merged = integers(linked(global, symbol).value), values = new int[original.length];
                    boolean[] found = new boolean[values.length];
                    for (Symbol index : type.getValue())
                        if (index.form.equals("int") && index.name.startsWith(symbol.name + "_")) {
                            // A styleable's name itself may contain underscores. Pick
                            // the longest matching array name for every index field.
                            boolean nested = false;
                            for (Symbol other : type.getValue())
                                if (other.form.equals("int[]") && other.name.length() > symbol.name.length() && index.name.startsWith(other.name + "_")) {
                                    nested = true;
                                    break;
                                }
                            if (nested)
                                continue;
                            int position = Integer.decode(index.value), at = Integer.decode(linked(global, index).value);
                            if (position < 0 || position >= values.length || at < 0 || at >= merged.length)
                                throw new IOException("invalid styleable index " + index.name);
                            if (found[position] && values[position] != merged[at])
                                throw new IOException("conflicting AAR styleable index " + index.name);
                            values[position] = merged[at];
                            found[position] = true;
                        }
                    List<String> array = new ArrayList<>();
                    for (int i = 0; i < values.length; i++) {
                        if (!found[i])
                            throw new IOException("missing AAR styleable index " + symbol.name + "[" + i + "]");
                        array.add(String.format("0x%08x", values[i]));
                    }
                    value = "{ " + String.join(", ", array) + " }";
                } else {
                    Symbol owner = symbol.type.equals("styleable") ? styleableOwner(symbol, symbols) : null;
                    value = symbol.type.equals("styleable") && (owner == null || !placeholderStyleable(owner, symbols)) ? symbol.value : linked(global, symbol).value;
                }
                out.append("    public static final ").append(symbol.form).append(' ').append(symbol.name).append(" = ").append(value).append(";\n");
            }
            out.append("  }\n");
        }
        return out.append("}\n").toString();
    }

    static Map<String, Set<String>> resourceReferences(Path work) throws Exception {
        Map<String, Set<String>> result = new HashMap<>();
        for (String jar : Files.readAllLines(work.resolve("runtime-classpath.txt")))
            if (!jar.isBlank())
                try (ZipFile archive = new ZipFile(jar)) {
                    for (ZipEntry entry : Collections.list(archive.entries()))
                        if (entry.getName().endsWith(".class"))
                            try (DataInputStream in = new DataInputStream(archive.getInputStream(entry))) {
                                if (in.readInt() != 0xcafebabe)
                                    throw new IOException("invalid SDK class " + entry.getName());
                                in.readUnsignedShort();
                                in.readUnsignedShort();
                                int count = in.readUnsignedShort();
                                Object[] pool = new Object[count];
                                int[] tags = new int[count];
                                for (int i = 1; i < count; i++)
                                    switch (tags[i] = in.readUnsignedByte()) {
                                    case 1:
                                        pool[i] = in.readUTF();
                                        break;
                                    case 3:
                                    case 4:
                                        in.readInt();
                                        break;
                                    case 5:
                                    case 6:
                                        in.readLong();
                                        i++;
                                        break;
                                    case 7:
                                    case 8:
                                    case 16:
                                    case 19:
                                    case 20:
                                        pool[i] = in.readUnsignedShort();
                                        break;
                                    case 9:
                                    case 10:
                                    case 11:
                                    case 12:
                                    case 17:
                                    case 18:
                                        pool[i] = new int[] {in.readUnsignedShort(), in.readUnsignedShort()};
                                        break;
                                    case 15:
                                        in.readUnsignedByte();
                                        in.readUnsignedShort();
                                        break;
                                    default:
                                        throw new IOException("unknown SDK class constant");
                                    }
                                for (int i = 1; i < count; i++)
                                    if (tags[i] == 9) {
                                        int[] reference = (int[])pool[i];
                                        String owner = (String)pool[(Integer)pool[reference[0]]];
                                        int mark = owner.lastIndexOf("/R$");
                                        if (mark < 0)
                                            continue;
                                        int[] field = (int[])pool[reference[1]];
                                        String name = (String)pool[field[0]];
                                        result.computeIfAbsent(owner.substring(0, mark).replace('/', '.'), k -> new HashSet<>()).add(owner.substring(mark + 3) + ":" + name);
                                    }
                            }
                }
        return result;
    }

    static void resources(String[] args) throws Exception {
        if (args.length != 3)
            throw new IOException("resources WORK GENERATED MAIN_MANIFEST");
        Path work = Path.of(args[0]), generated = Path.of(args[1]);
        String application = parse(Path.of(args[2])).getDocumentElement().getAttribute("package");
        Path main = generated.resolve(application.replace('.', '/')).resolve("R.java");
        Map<String, Symbol> global = javaSymbols(main);
        Map<String, Map<String, Symbol>> libraries = new TreeMap<>();
        for (String line : Files.readAllLines(work.resolve("manifest-libraries.txt")))
            if (!line.isBlank()) {
                Path manifest = Path.of(line);
                String pkg = parse(manifest).getDocumentElement().getAttribute("package");
                if (pkg.isEmpty())
                    continue;
                if (pkg.equals(application))
                    throw new IOException("SDK resource namespace conflicts with the game: " + pkg);
                Map<String, Symbol> symbols = textSymbols(manifest.getParent().resolve("R.txt"));
                Map<String, Symbol> combined = libraries.computeIfAbsent(pkg, k -> new LinkedHashMap<>());
                for (Symbol symbol : symbols.values()) {
                    Symbol old = combined.putIfAbsent(symbol.key(), symbol);
                    if (old != null && (!old.form.equals(symbol.form) || (symbol.type.equals("styleable") && (symbol.form.equals("int[]") ? integers(old.value).length != integers(symbol.value).length : !old.value.equals(symbol.value)))))
                        throw new IOException("conflicting SDK resource namespace " + pkg + ":" + symbol.key());
                }
            }
        Map<String, Set<String>> required = resourceReferences(work);
        for (var entry : libraries.entrySet())
            write(generated.resolve(entry.getKey().replace('.', '/')).resolve("R.java"), resourceJava(entry.getKey(), entry.getValue(), global, required.getOrDefault(entry.getKey(), Set.of())));
        System.out.println("store SDK: linked resource classes for " + libraries.size() + " library namespaces");
    }

    static void optimizeApk(Path apk) throws IOException {
        Path pending = Files.createTempFile(apk.toAbsolutePath().getParent(), "apk-", ".zip");
        try {
            try (ZipFile source = new ZipFile(apk.toFile());
                 ZipOutputStream output = new ZipOutputStream(Files.newOutputStream(pending))) {
                output.setLevel(Deflater.BEST_COMPRESSION);
                for (var entries = source.entries(); entries.hasMoreElements();) {
                    ZipEntry original = entries.nextElement();
                    ZipEntry entry = new ZipEntry(original.getName());
                    entry.setTimeLocal(original.getTimeLocal());
                    entry.setMethod(original.getMethod());
                    if (entry.getMethod() == ZipEntry.STORED) {
                        entry.setSize(original.getSize());
                        entry.setCrc(original.getCrc());
                    }
                    output.putNextEntry(entry);
                    try (InputStream bytes = source.getInputStream(original)) {
                        bytes.transferTo(output);
                    }
                    output.closeEntry();
                }
            }
            if (Files.size(pending) < Files.size(apk)) {
                Files.move(pending, apk, StandardCopyOption.REPLACE_EXISTING);
            }
        } finally {
            Files.deleteIfExists(pending);
        }
    }

    public static void main(String[] args) throws Exception {
        try {
            if (args.length == 0)
                throw new IOException("SDK command required");
            switch (args[0]) {
            case "prepare":
                prepare(Arrays.copyOfRange(args, 1, args.length));
                break;
            case "merge":
                merge(Arrays.copyOfRange(args, 1, args.length));
                break;
            case "overlay":
                overlay(Arrays.copyOfRange(args, 1, args.length));
                break;
            case "optimize-apk":
                if (args.length != 2)
                    throw new IOException("optimize-apk UNSIGNED_APK");
                optimizeApk(Path.of(args[1]));
                break;
            case "sign-bundle":
                signBundle(Arrays.copyOfRange(args, 1, args.length));
                break;
            case "verify-bundle":
                if (args.length != 3)
                    throw new IOException("verify-bundle FILE EXPECTED_SHA256");
                verifyBundleSignature(Path.of(args[1]), args[2]);
                break;
            case "resources":
                resources(Arrays.copyOfRange(args, 1, args.length));
                break;
            default:
                throw new IOException("unknown SDK command");
            }
        } catch (Exception e) {
            Throwable error = e;
            while (error instanceof InvocationTargetException && error.getCause() != null)
                error = error.getCause();
            System.err.println("store SDK: " + redact(error.toString()));
            System.exit(1);
        }
    }
}
