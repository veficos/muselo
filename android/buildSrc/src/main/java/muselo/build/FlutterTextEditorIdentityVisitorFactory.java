package muselo.build;

import com.android.build.api.instrumentation.AsmClassVisitorFactory;
import com.android.build.api.instrumentation.ClassContext;
import com.android.build.api.instrumentation.ClassData;
import com.android.build.api.instrumentation.InstrumentationParameters;
import org.objectweb.asm.ClassVisitor;
import org.objectweb.asm.FieldVisitor;
import org.objectweb.asm.Label;
import org.objectweb.asm.MethodVisitor;
import org.objectweb.asm.Opcodes;

/** Expose the pinned embedding's active framework editor to Android window-focus IME policy. */
public abstract class FlutterTextEditorIdentityVisitorFactory
    implements AsmClassVisitorFactory<InstrumentationParameters.None> {
  static final String VIEW = "io/flutter/embedding/android/FlutterView";
  static final String PLUGIN = "io/flutter/plugin/editing/TextInputPlugin";
  static final String TARGET = PLUGIN + "$InputTarget";
  static final String TARGET_TYPE = TARGET + "$Type";
  static final String CONFIG = "io/flutter/embedding/engine/systemchannels/TextInputChannel$Configuration";
  static final String INPUT_TYPE = "io/flutter/embedding/engine/systemchannels/TextInputChannel$InputType";
  static final String TEXT_TYPE = "io/flutter/embedding/engine/systemchannels/TextInputChannel$TextInputType";
  static final String ACTIVE = "hasActiveFrameworkEditor";

  @Override public boolean isInstrumentable(ClassData data) {
    String name = data.getClassName().replace('.', '/');
    return name.equals(VIEW) || name.equals(PLUGIN);
  }

  @Override public ClassVisitor createClassVisitor(ClassContext context, ClassVisitor next) {
    return editorIdentityVisitor(context.getCurrentClassData().getClassName().replace('.', '/'), next);
  }

  static ClassVisitor editorIdentityVisitor(String owner, ClassVisitor next) {
    if (!owner.equals(VIEW) && !owner.equals(PLUGIN)) {
      throw new IllegalArgumentException("Unexpected editor-identity class: " + owner);
    }
    return new ClassVisitor(Opcodes.ASM9, next) {
      int fields;
      int entryPoints;
      boolean collision;
      @Override public FieldVisitor visitField(int access, String name, String desc,
          String signature, Object value) {
        if ((access & Opcodes.ACC_STATIC) == 0) {
          if (owner.equals(VIEW) && name.equals("textInputPlugin") && desc.equals("L" + PLUGIN + ";")) fields++;
          if (owner.equals(PLUGIN) && name.equals("inputTarget") && desc.equals("L" + TARGET + ";")) fields++;
          if (owner.equals(PLUGIN) && name.equals("configuration") && desc.equals("L" + CONFIG + ";")) fields++;
        }
        return super.visitField(access, name, desc, signature, value);
      }
      @Override public MethodVisitor visitMethod(int access, String name, String desc,
          String signature, String[] exceptions) {
        if (name.equals(owner.equals(VIEW) ? "onCheckIsTextEditor" : ACTIVE)) collision = true;
        if ((access & Opcodes.ACC_STATIC) == 0) {
          if (owner.equals(VIEW) && name.equals("onCreateInputConnection") &&
              desc.equals("(Landroid/view/inputmethod/EditorInfo;)Landroid/view/inputmethod/InputConnection;")) entryPoints++;
          if (owner.equals(PLUGIN) && name.equals("setTextInputClient") &&
              desc.equals("(IL" + CONFIG + ";)V")) entryPoints++;
          if (owner.equals(PLUGIN) && name.equals("clearTextInputClient") && desc.equals("()V")) entryPoints++;
        }
        return super.visitMethod(access, name, desc, signature, exceptions);
      }
      @Override public void visitEnd() {
        int expected = owner.equals(VIEW) ? 1 : 2;
        if (collision || fields != expected || entryPoints != expected) {
          throw new IllegalStateException("Unsupported Flutter editor-identity bytecode: " + owner +
              ", fields=" + fields + ", entryPoints=" + entryPoints + ", collision=" + collision);
        }
        MethodVisitor m = super.visitMethod(Opcodes.ACC_PUBLIC,
            owner.equals(VIEW) ? "onCheckIsTextEditor" : ACTIVE, "()Z", null, null);
        m.visitCode();
        Label inactive = new Label();
        if (owner.equals(VIEW)) {
          // Like TextView, editor identity is not conditional on native hasFocus().
          // Android already selects the focused view before computing start-input flags.
          m.visitVarInsn(Opcodes.ALOAD, 0);
          m.visitFieldInsn(Opcodes.GETFIELD, VIEW, "textInputPlugin", "L" + PLUGIN + ";");
          m.visitVarInsn(Opcodes.ASTORE, 1);
          m.visitVarInsn(Opcodes.ALOAD, 1);
          m.visitJumpInsn(Opcodes.IFNULL, inactive);
          m.visitVarInsn(Opcodes.ALOAD, 1);
          m.visitMethodInsn(Opcodes.INVOKEVIRTUAL, PLUGIN, ACTIVE, "()Z", false);
          m.visitInsn(Opcodes.IRETURN);
        } else {
          // setClient identifies the logically focused framework editor; clearClient
          // removes it. Platform-view clients keep their existing native ownership.
          m.visitVarInsn(Opcodes.ALOAD, 0);
          m.visitFieldInsn(Opcodes.GETFIELD, PLUGIN, "inputTarget", "L" + TARGET + ";");
          m.visitVarInsn(Opcodes.ASTORE, 1);
          m.visitVarInsn(Opcodes.ALOAD, 1);
          m.visitJumpInsn(Opcodes.IFNULL, inactive);
          m.visitVarInsn(Opcodes.ALOAD, 1);
          m.visitFieldInsn(Opcodes.GETFIELD, TARGET, "type", "L" + TARGET_TYPE + ";");
          m.visitFieldInsn(Opcodes.GETSTATIC, TARGET_TYPE, "FRAMEWORK_CLIENT", "L" + TARGET_TYPE + ";");
          m.visitJumpInsn(Opcodes.IF_ACMPNE, inactive);
          m.visitVarInsn(Opcodes.ALOAD, 0);
          m.visitFieldInsn(Opcodes.GETFIELD, PLUGIN, "configuration", "L" + CONFIG + ";");
          m.visitVarInsn(Opcodes.ASTORE, 2);
          m.visitVarInsn(Opcodes.ALOAD, 2);
          m.visitJumpInsn(Opcodes.IFNULL, inactive);
          m.visitVarInsn(Opcodes.ALOAD, 2);
          m.visitFieldInsn(Opcodes.GETFIELD, CONFIG, "inputType", "L" + INPUT_TYPE + ";");
          m.visitVarInsn(Opcodes.ASTORE, 3);
          m.visitVarInsn(Opcodes.ALOAD, 3);
          m.visitJumpInsn(Opcodes.IFNULL, inactive);
          m.visitVarInsn(Opcodes.ALOAD, 3);
          m.visitFieldInsn(Opcodes.GETFIELD, INPUT_TYPE, "type", "L" + TEXT_TYPE + ";");
          m.visitVarInsn(Opcodes.ASTORE, 4);
          m.visitVarInsn(Opcodes.ALOAD, 4);
          m.visitJumpInsn(Opcodes.IFNULL, inactive);
          m.visitVarInsn(Opcodes.ALOAD, 4);
          m.visitFieldInsn(Opcodes.GETSTATIC, TEXT_TYPE, "NONE", "L" + TEXT_TYPE + ";");
          m.visitJumpInsn(Opcodes.IF_ACMPEQ, inactive);
          m.visitInsn(Opcodes.ICONST_1);
          m.visitInsn(Opcodes.IRETURN);
        }
        m.visitLabel(inactive);
        // All inactive paths discard temporary locals; keep a valid standalone
        // stack map as well as the existing AGP frame-computation policy.
        m.visitFrame(Opcodes.F_FULL, 1, new Object[] {owner}, 0, new Object[0]);
        m.visitInsn(Opcodes.ICONST_0);
        m.visitInsn(Opcodes.IRETURN);
        m.visitMaxs(2, owner.equals(VIEW) ? 2 : 5);
        m.visitEnd();
        super.visitEnd();
      }
    };
  }
}
