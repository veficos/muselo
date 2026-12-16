package muselo.build;

import com.android.build.api.instrumentation.*;
import java.io.*;
import java.util.*;
import java.util.jar.*;
import org.gradle.api.file.ConfigurableFileCollection;
import org.gradle.api.tasks.Classpath;
import org.objectweb.asm.*;

/** Scoped hint export for reviewed MuseloInput nodes in the exact resolved embedding. */
public abstract class MuseloInputHintVisitorFactory
    implements AsmClassVisitorFactory<MuseloInputHintVisitorFactory.Parameters> {
  public interface Parameters extends InstrumentationParameters {
    @Classpath ConfigurableFileCollection getEmbeddingArtifacts();
  }
  @Override public boolean isInstrumentable(ClassData data) {
    return isTarget(data.getClassName().replace('.', '/'));
  }
  static boolean isTarget(String owner) {
    return owner.equals(MuseloInputHintTransformer.BRIDGE) || owner.equals(MuseloInputHintTransformer.NODE)
        || owner.equals(MuseloInputHintTransformer.ROLE);
  }
  @Override public ClassVisitor createClassVisitor(ClassContext context, ClassVisitor next) {
    return checkedVisitor(context.getCurrentClassData().getClassName().replace('.', '/'), next,
        getParameters().get().getEmbeddingArtifacts().getFiles());
  }
  static byte[] canonical(byte[] bytes) {
    ClassWriter canonical = new ClassWriter(0);
    // AGP can expand/omit stack-map frames before calling its visitor chain.
    // Compare the full instruction/field/annotation/debug stream without frames;
    // raw class hashes are checked independently against the resolved artifact.
    new ClassReader(bytes).accept(canonical, ClassReader.SKIP_FRAMES);
    return canonical.toByteArray();
  }
  static ClassVisitor checkedVisitor(String owner, ClassVisitor next, Set<File> artifacts) {
    if (!isTarget(owner)) throw new IllegalArgumentException("Unexpected class: " + owner);
    if (artifacts.size() != 1) throw new IllegalStateException("Expected one resolved Flutter embedding, got " + artifacts);
    byte[] original;
    File input = artifacts.iterator().next();
    try (JarFile jar = new JarFile(input)) {
      // Check both members before accepting either visitor. This also rejects a
      // profile embedding, mixed generation, reapplication and altered original.
      byte[] bridge = read(jar, MuseloInputHintTransformer.BRIDGE);
      byte[] node = read(jar, MuseloInputHintTransformer.NODE);
      String bridgeHash = sha(bridge), nodeHash = sha(node);
      // Flutter 3.47 builds node info in BaseRoleConfigurator, which is patched as a third member.
      boolean modern = MuseloInputHintTransformer.MODERN_BRIDGE.contains(bridgeHash);
      byte[] role = modern ? read(jar, MuseloInputHintTransformer.ROLE) : null;
      if (!modern && owner.equals(MuseloInputHintTransformer.ROLE)) {
        throw new IllegalStateException("Role configurator patch requested for a pre-3.47 embedding");
      }
      MuseloInputHintTransformer.transform(MuseloInputHintTransformer.BRIDGE, bridge);
      MuseloInputHintTransformer.transform(MuseloInputHintTransformer.NODE, node);
      if (role != null) MuseloInputHintTransformer.transform(MuseloInputHintTransformer.ROLE, role);
      String roleHash = role == null ? null : sha(role);
      boolean paired = bridgeHash.equals("a9ae7e83b87838666182f15e6656aff275f51d4c23c53bcfe56b9e2a8035b7be") && nodeHash.equals("7c8d36a703f412322e00fc242e9874086d029fbc2e481a1fca03439fafd61725")
          || bridgeHash.equals("6a49a4f9572cc0890a140e0c68cd50d8b4085bb8ab23fd6483fe6e0b1130d2ed") && nodeHash.equals("dad12e8ff6e50509d8251cdf9e81ec4d1a22cc179be91b773b0ce9f7acf1aac2")
          // Flutter 3.47.9 release, then debug.
          || bridgeHash.equals("9683a9a379fe5678ff7bf69c62cda022c68a7acadf5938f1493d0df3aacdeb32") && nodeHash.equals("3e7bd40e10a0b8f25859e08ea34b20ed98face5613c38f898b4301a50391aed4") && "4863cc9af44f1e3d5421c0930c329ae8ec4d479de263162edd8017ddedc26f88".equals(roleHash)
          || bridgeHash.equals("913b45eb91424b78cced04121a6a9e1801e3a5ed1fe89a460636199b5df9134f") && nodeHash.equals("0f9dec37bd864d29bbe35758db15d0d8380de51e0225677211bfaefd6ed18f6e") && "183d67762e086bbbf5d776c7ec56874c9f0dd3f18bb63ca02eb474ef67e68d05".equals(roleHash);
      if (!paired) throw new IllegalStateException("Mixed debug/release embedding class set");
      original = owner.equals(MuseloInputHintTransformer.BRIDGE) ? bridge : owner.equals(MuseloInputHintTransformer.NODE) ? node : role;
    } catch (IOException e) {
      throw new IllegalStateException("Cannot inspect resolved embedding " + input, e);
    }
    byte[] expected = canonical(original);
    ClassWriter incoming = new ClassWriter(0);
    return new ClassVisitor(Opcodes.ASM9, incoming) {
      @Override public void visitEnd() {
        super.visitEnd();
        if (!Arrays.equals(expected, canonical(incoming.toByteArray()))) {
          throw new IllegalStateException("AGP class stream differs from pinned resolved original: " + owner);
        }
        // Use the already hash-verified original, after complete stream equality.
        // AGP's configured frame mode processes this output in the normal chain.
        new ClassReader(MuseloInputHintTransformer.transform(owner, original)).accept(next, 0);
      }
    };
  }
  private static String sha(byte[] bytes) {
    try { return java.util.HexFormat.of().formatHex(java.security.MessageDigest.getInstance("SHA-256").digest(bytes)); }
    catch (java.security.NoSuchAlgorithmException e) { throw new IllegalStateException(e); }
  }
  private static byte[] read(JarFile jar, String owner) throws IOException {
    JarEntry entry = jar.getJarEntry(owner + ".class");
    if (entry == null) throw new IllegalStateException("Resolved embedding missing " + owner);
    try (InputStream stream = jar.getInputStream(entry)) { return stream.readAllBytes(); }
  }
}
