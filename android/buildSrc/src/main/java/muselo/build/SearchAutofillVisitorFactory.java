package muselo.build;

import com.android.build.api.instrumentation.*;
import org.objectweb.asm.*;

/** Route hint assignment through the app only for the pinned embedding's autofill tree. */
public abstract class SearchAutofillVisitorFactory implements AsmClassVisitorFactory<InstrumentationParameters.None> {
  @Override public boolean isInstrumentable(ClassData data) {
    return data.getClassName().equals("io.flutter.plugin.editing.TextInputPlugin");
  }
  @Override public ClassVisitor createClassVisitor(ClassContext context, ClassVisitor next) {
    return new ClassVisitor(Opcodes.ASM9, next) {
      int matches;
      @Override public MethodVisitor visitMethod(int access, String name, String desc, String signature, String[] exceptions) {
        MethodVisitor mv = super.visitMethod(access, name, desc, signature, exceptions);
        if (!name.equals("onProvideAutofillVirtualStructure") || !desc.equals("(Landroid/view/ViewStructure;I)V")) return mv;
        return new MethodVisitor(Opcodes.ASM9, mv) {
          @Override public void visitMethodInsn(int op, String owner, String method, String descriptor, boolean itf) {
            if (op == Opcodes.INVOKEVIRTUAL && owner.equals("android/view/ViewStructure") && method.equals("setAutofillHints") && descriptor.equals("([Ljava/lang/String;)V")) {
              matches++;
              super.visitMethodInsn(Opcodes.INVOKESTATIC, "com/muselo/app/flutter/SearchAutofill", "applyHints", "(Landroid/view/ViewStructure;[Ljava/lang/String;)V", false);
            } else super.visitMethodInsn(op, owner, method, descriptor, itf);
          }
        };
      }
      @Override public void visitEnd() {
        if (matches != 1) throw new IllegalStateException("Unexpected Flutter autofill bytecode: " + matches);
        super.visitEnd();
      }
    };
  }
}
