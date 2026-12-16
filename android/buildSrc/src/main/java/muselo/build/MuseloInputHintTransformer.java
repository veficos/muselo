package muselo.build;
import java.nio.file.*;
import java.util.jar.*;
import java.io.*;
import org.objectweb.asm.*;
public final class MuseloInputHintTransformer {
 static final String RETAINED="com/muselo/app/flutter/RetainedBodyAccessibility", BLOCKED="muselo_retained_body_blocked_v1", CLOSED="muselo_retained_body_closed_v1";
 static final String BRIDGE="io/flutter/view/AccessibilityBridge", NODE=BRIDGE+"$SemanticsNode", INFO="android/view/accessibility/AccessibilityNodeInfo", MARKER="muselo_input_hint_v1", TEXT_MARKER="muselo_input_hint_text_v1", SET_TEXT_MARKER="muselo_input_hint_text_set_v1";
 static final String CLEAR_LABEL="muselo_input_clear_focus_v1", CUSTOM=BRIDGE+"$CustomAccessibilityAction";
 // Flutter 3.47 moved node-info construction into BaseRoleConfigurator.configure*(result,node).
 static final String ROLE="io/flutter/view/BaseRoleConfigurator";
 static final String ROLE_METHOD="(L"+INFO+";L"+NODE+";)V";
 // Reviewed embeddings: Flutter 3.32.8 (engine ef0cd000) and Flutter 3.47.9 (engine 89c39edf), release + debug.
 static final java.util.Set<String> LEGACY_BRIDGE=java.util.Set.of("a9ae7e83b87838666182f15e6656aff275f51d4c23c53bcfe56b9e2a8035b7be","6a49a4f9572cc0890a140e0c68cd50d8b4085bb8ab23fd6483fe6e0b1130d2ed");
 static final java.util.Set<String> LEGACY_NODE=java.util.Set.of("7c8d36a703f412322e00fc242e9874086d029fbc2e481a1fca03439fafd61725","dad12e8ff6e50509d8251cdf9e81ec4d1a22cc179be91b773b0ce9f7acf1aac2");
 static final java.util.Set<String> MODERN_BRIDGE=java.util.Set.of("9683a9a379fe5678ff7bf69c62cda022c68a7acadf5938f1493d0df3aacdeb32","913b45eb91424b78cced04121a6a9e1801e3a5ed1fe89a460636199b5df9134f");
 static final java.util.Set<String> MODERN_NODE=java.util.Set.of("3e7bd40e10a0b8f25859e08ea34b20ed98face5613c38f898b4301a50391aed4","0f9dec37bd864d29bbe35758db15d0d8380de51e0225677211bfaefd6ed18f6e");
 static final java.util.Set<String> MODERN_ROLE=java.util.Set.of("4863cc9af44f1e3d5421c0930c329ae8ec4d479de263162edd8017ddedc26f88","183d67762e086bbbf5d776c7ec56874c9f0dd3f18bb63ca02eb474ef67e68d05");
 static final ThreadLocal<Boolean> MODERN=new ThreadLocal<>();
 static boolean modern(){Boolean m=MODERN.get();if(m==null)throw new IllegalStateException("No embedding generation bound");return m;}
 /** Helpers the 3.47 role configurator calls must be package-visible; 3.32.8 output keeps them private. */
 static int shared(){return modern()?Opcodes.ACC_STATIC:Opcodes.ACC_PRIVATE|Opcodes.ACC_STATIC;}
 // 3.32.8 reaches private SemanticsNode/CustomAccessibilityAction members through synthetic
 // accessors; 3.47 made those members package-private and dropped the accessors.
 static void nodeIdentifier(MethodVisitor m){m.visitMethodInsn(Opcodes.INVOKESTATIC,NODE,modern()?"access$1400":"access$1800","(L"+NODE+";)Ljava/lang/String;",false);}
 static void nodeHasFlag(MethodVisitor m){if(modern())m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,NODE,"hasFlag","(L"+BRIDGE+"$Flag;)Z",false);else m.visitMethodInsn(Opcodes.INVOKESTATIC,NODE,"access$2000","(L"+NODE+";L"+BRIDGE+"$Flag;)Z",false);}
 static void nodeHasAction(MethodVisitor m){if(modern())m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,NODE,"hasAction","(L"+BRIDGE+"$Action;)Z",false);else m.visitMethodInsn(Opcodes.INVOKESTATIC,NODE,"access$2300","(L"+NODE+";L"+BRIDGE+"$Action;)Z",false);}
 static void nodeValue(MethodVisitor m){if(modern())m.visitFieldInsn(Opcodes.GETFIELD,NODE,"value","Ljava/lang/String;");else m.visitMethodInsn(Opcodes.INVOKESTATIC,NODE,"access$2500","(L"+NODE+";)Ljava/lang/String;",false);}
 static void nodeCustomActions(MethodVisitor m){if(modern())m.visitFieldInsn(Opcodes.GETFIELD,NODE,"customAccessibilityActions","Ljava/util/List;");else m.visitMethodInsn(Opcodes.INVOKESTATIC,NODE,"access$3600","(L"+NODE+";)Ljava/util/List;",false);}
 /** Stack (node,int) -> (int), exactly like the 3.32.8 access$2102/access$2202 setters. */
 static void nodeSetSelection(MethodVisitor m,boolean base){if(modern()){m.visitInsn(Opcodes.DUP_X1);m.visitFieldInsn(Opcodes.PUTFIELD,NODE,base?"textSelectionBase":"textSelectionExtent","I");}else m.visitMethodInsn(Opcodes.INVOKESTATIC,NODE,base?"access$2102":"access$2202","(L"+NODE+";I)I",false);}
 static void customResourceId(MethodVisitor m){if(modern())m.visitFieldInsn(Opcodes.GETFIELD,CUSTOM,"resourceId","I");else m.visitMethodInsn(Opcodes.INVOKESTATIC,CUSTOM,"access$3700","(L"+CUSTOM+";)I",false);}
 static void customLabel(MethodVisitor m){if(modern())m.visitFieldInsn(Opcodes.GETFIELD,CUSTOM,"label","Ljava/lang/String;");else m.visitMethodInsn(Opcodes.INVOKESTATIC,CUSTOM,"access$3800","(L"+CUSTOM+";)Ljava/lang/String;",false);}
 static void customId(MethodVisitor m){if(modern())m.visitFieldInsn(Opcodes.GETFIELD,CUSTOM,"id","I");else m.visitMethodInsn(Opcodes.INVOKESTATIC,CUSTOM,"access$4600","(L"+CUSTOM+";)I",false);}
 static String hitTestAccessor(){return modern()?"access$2300":"access$4700";}
 static String updateWithAccessor(){return modern()?"access$2400":"access$4900";}

 static byte[] transform(String owner,byte[] bytes){
  String digest;
  try { digest=java.util.HexFormat.of().formatHex(java.security.MessageDigest.getInstance("SHA-256").digest(bytes)); } catch(Exception e){throw new IllegalStateException(e);}
  boolean legacy=owner.equals(BRIDGE)?LEGACY_BRIDGE.contains(digest):owner.equals(NODE)&&LEGACY_NODE.contains(digest);
  boolean modern=owner.equals(BRIDGE)?MODERN_BRIDGE.contains(digest):owner.equals(NODE)?MODERN_NODE.contains(digest):owner.equals(ROLE)&&MODERN_ROLE.contains(digest);
  if(!legacy&&!modern)throw new IllegalStateException("Unreviewed embedding class digest: "+owner+" "+digest);
  MODERN.set(modern);
  try{return owner.equals(ROLE)?transformRole(bytes):transformBridgeOrNode(owner,bytes);}finally{MODERN.remove();}
 }
 /** 3.47: the four node-info hooks 3.32.8 applied inside createAccessibilityNodeInfo, same order and arguments. */
 static byte[] transformRole(byte[] bytes){
  ClassReader reader=new ClassReader(bytes);
  ClassWriter writer=new ClassWriter(reader,ClassWriter.COMPUTE_MAXS);
  int[] actions={0},selections={0},editables={0},hints={0},stray={0};
  reader.accept(new ClassVisitor(Opcodes.ASM9,writer){
   @Override public MethodVisitor visitMethod(int access,String name,String desc,String sig,String[] ex){
    MethodVisitor out=super.visitMethod(access,name,desc,sig,ex);
    // Every configure*(result,node) instance method binds result to local1 and node to local2.
    boolean hooked=(access&Opcodes.ACC_STATIC)==0&&desc.equals(ROLE_METHOD)&&name.startsWith("configure");
    return new MethodVisitor(Opcodes.ASM9,out){
     @Override public void visitMethodInsn(int op,String target,String method,String signature,boolean iface){
      boolean site=target.equals(INFO)&&((method.equals("addAction")&&signature.equals("(L"+INFO+"$AccessibilityAction;)V"))||(method.equals("setTextSelection")&&signature.equals("(II)V"))||(method.equals("setEditable")&&signature.equals("(Z)V"))||(method.equals("setHintText")&&signature.equals("(Ljava/lang/CharSequence;)V")));
      if(!site){super.visitMethodInsn(op,target,method,signature,iface);return;}
      if(!hooked){stray[0]++;super.visitMethodInsn(op,target,method,signature,iface);return;}
      if(op!=Opcodes.INVOKEVIRTUAL)throw new IllegalStateException("Unexpected role configurator opcode: "+method);
      switch(method){
       case "addAction":actions[0]++;super.visitVarInsn(Opcodes.ALOAD,2);super.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloInputFocusPublicAction","(L"+INFO+";L"+INFO+"$AccessibilityAction;L"+NODE+";)V",false);return;
       case "setTextSelection":selections[0]++;super.visitVarInsn(Opcodes.ALOAD,2);super.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloSetInputSelection","(L"+INFO+";IIL"+NODE+";)V",false);return;
       case "setEditable":editables[0]++;super.visitInsn(Opcodes.DUP2);super.visitMethodInsn(op,target,method,signature,iface);super.visitInsn(Opcodes.POP);
        super.visitVarInsn(Opcodes.ALOAD,2);nodeIdentifier(mv);super.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloSetPlainInputType","(L"+INFO+";Ljava/lang/String;)V",false);return;
       default:hints[0]++;super.visitInsn(Opcodes.DUP2);super.visitMethodInsn(op,target,method,signature,iface);super.visitInsn(Opcodes.POP);
        super.visitVarInsn(Opcodes.ALOAD,2);nodeIdentifier(mv);super.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloAdaptInputHint","(L"+INFO+";Ljava/lang/String;)L"+INFO+";",false);super.visitInsn(Opcodes.POP);
      }
     }
    };
   }
   @Override public void visitEnd(){
    if(stray[0]!=0||actions[0]!=3||selections[0]!=1||editables[0]!=1||hints[0]!=1)
     throw new IllegalStateException("Role configurator hook drift: stray="+stray[0]+" actions="+actions[0]+" selection="+selections[0]+" editable="+editables[0]+" hint="+hints[0]);
    super.visitEnd();
   }
  },0);
  return writer.toByteArray();
 }
 static byte[] transformBridgeOrNode(String owner,byte[] bytes){
  ClassReader reader=new ClassReader(bytes);
  ClassWriter writer=new ClassWriter(reader,ClassWriter.COMPUTE_MAXS);
  int[] matched={0},returns={0},collisions={0},publicIds={0},selections={0},childEdges={0},importance={0},actions={0},hoverHits={0},inputTypes={0},setTexts={0},setTextArgs={0},setTextReturns={0},focusActions={0},focusUpdates={0},focusCustomUpdates={0};
  reader.accept(new ClassVisitor(Opcodes.ASM9,writer){
   @Override public FieldVisitor visitField(int access,String name,String desc,String sig,Object value){
    if(name.equals("museloInputClearResourceIds"))collisions[0]++;
    return super.visitField(access,name,desc,sig,value);
   }
   @Override public MethodVisitor visitMethod(int access,String name,String desc,String sig,String[] ex){
    if(name.startsWith("museloInputFocus")||name.startsWith("museloInputClear")||name.startsWith("museloSetText")||name.equals("museloIsPlainInputIdentifier")||name.equals("museloIsInputHint")||name.equals("museloSetPlainInputType")||name.startsWith("museloRetained")||name.equals("museloAdaptInputHint")||name.equals("museloPublicInputViewId")||name.equals("museloSetInputSelection"))collisions[0]++;
    MethodVisitor out=super.visitMethod(access,name,desc,sig,ex);
    if(owner.equals(NODE)&&name.equals("getTextFieldHint")&&desc.equals("()Ljava/lang/CharSequence;")){
     matched[0]++;
     return new MethodVisitor(Opcodes.ASM9,out){
      @Override public void visitCode(){
       super.visitCode();Label original=new Label();
       visitVarInsn(Opcodes.ALOAD,0);visitFieldInsn(Opcodes.GETFIELD,NODE,"identifier","Ljava/lang/String;");
       visitMethodInsn(Opcodes.INVOKESTATIC,NODE,"museloIsInputHint","(Ljava/lang/String;)Z",false);visitJumpInsn(Opcodes.IFEQ,original);
       visitVarInsn(Opcodes.ALOAD,0);visitMethodInsn(Opcodes.INVOKESPECIAL,NODE,"getHint","()Ljava/lang/CharSequence;",false);visitInsn(Opcodes.ARETURN);
       visitLabel(original);visitFrame(Opcodes.F_SAME,0,null,0,null);
      }
     };
    }
    if(owner.equals(BRIDGE)&&name.equals("performSetText")&&desc.equals("(L"+NODE+";ILandroid/os/Bundle;)Z")){
     setTexts[0]++;
     return new MethodVisitor(Opcodes.ASM9,out){
      @Override public void visitCode(){
       super.visitCode();Label keep=new Label();
       super.visitLdcInsn(SET_TEXT_MARKER);super.visitVarInsn(Opcodes.ALOAD,1);
       nodeIdentifier(mv);
       super.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"java/lang/String","equals","(Ljava/lang/Object;)Z",false);super.visitJumpInsn(Opcodes.IFEQ,keep);
       super.visitVarInsn(Opcodes.ALOAD,1);super.visitFieldInsn(Opcodes.GETSTATIC,BRIDGE+"$Action","SET_TEXT","L"+BRIDGE+"$Action;");
       nodeHasAction(mv);super.visitJumpInsn(Opcodes.IFNE,keep);
       super.visitInsn(Opcodes.ICONST_0);super.visitInsn(Opcodes.IRETURN);
       super.visitLabel(keep);super.visitFrame(Opcodes.F_SAME,0,null,0,null);
      }
      @Override public void visitMethodInsn(int op,String target,String method,String signature,boolean iface){
       if(target.equals("android/os/Bundle")&&method.equals("getString")&&signature.equals("(Ljava/lang/String;)Ljava/lang/String;")){
        if(op!=Opcodes.INVOKEVIRTUAL)throw new IllegalStateException("Unexpected set-text argument opcode");setTextArgs[0]++;
        super.visitVarInsn(Opcodes.ALOAD,1);super.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloSetTextArgument","(Landroid/os/Bundle;Ljava/lang/String;L"+NODE+";)Ljava/lang/String;",false);return;
       }
       super.visitMethodInsn(op,target,method,signature,iface);
      }
      @Override public void visitInsn(int opcode){
       if(opcode==Opcodes.IRETURN){
        setTextReturns[0]++;super.visitVarInsn(Opcodes.ALOAD,1);super.visitVarInsn(Opcodes.ALOAD,4);
        super.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloSetTextSelection","(L"+NODE+";Ljava/lang/String;)V",false);
       }
       super.visitInsn(opcode);
      }
     };
    }
    if(owner.equals(BRIDGE)&&name.equals("updateSemantics")&&desc.equals("(Ljava/nio/ByteBuffer;[Ljava/lang/String;[Ljava/nio/ByteBuffer;)V")){
     return new MethodVisitor(Opcodes.ASM9,out){
      @Override public void visitMethodInsn(int op,String target,String method,String signature,boolean iface){
       super.visitMethodInsn(op,target,method,signature,iface);
       if(target.equals(NODE)&&method.equals(updateWithAccessor())&&signature.equals("(L"+NODE+";Ljava/nio/ByteBuffer;[Ljava/lang/String;[Ljava/nio/ByteBuffer;)V")){
        if(op!=Opcodes.INVOKESTATIC)throw new IllegalStateException("Unexpected semantics update opcode");focusUpdates[0]++;
        // Both exact pinned embeddings store the just-updated node in local6.
        super.visitVarInsn(Opcodes.ALOAD,0);super.visitVarInsn(Opcodes.ALOAD,6);
        super.visitMethodInsn(Opcodes.INVOKESPECIAL,BRIDGE,"museloInputFocusUpdate","(L"+NODE+";)V",false);
       }
      }
     };
    }
    if(owner.equals(BRIDGE)&&name.equals("updateCustomAccessibilityActions")&&desc.equals("(Ljava/nio/ByteBuffer;[Ljava/lang/String;)V")){
     return new MethodVisitor(Opcodes.ASM9,out){
      @Override public void visitInsn(int opcode){
       if(opcode==Opcodes.RETURN){focusCustomUpdates[0]++;super.visitVarInsn(Opcodes.ALOAD,0);super.visitMethodInsn(Opcodes.INVOKESPECIAL,BRIDGE,"museloInputFocusCustomUpdate","()V",false);}
       super.visitInsn(opcode);
      }
     };
    }
    if(owner.equals(BRIDGE)&&name.equals("performAction")&&desc.equals("(IILandroid/os/Bundle;)Z")){
     actions[0]++;
     return new MethodVisitor(Opcodes.ASM9,out){
      @Override public void visitCode(){
       super.visitCode();Label keep=new Label();
       super.visitVarInsn(Opcodes.ALOAD,0);super.visitVarInsn(Opcodes.ILOAD,1);
       super.visitMethodInsn(Opcodes.INVOKESPECIAL,BRIDGE,"museloRetainedReject","(I)Z",false);super.visitJumpInsn(Opcodes.IFEQ,keep);
       super.visitInsn(Opcodes.ICONST_0);super.visitInsn(Opcodes.IRETURN);
       super.visitLabel(keep);super.visitFrame(Opcodes.F_SAME,0,null,0,null);
       Label original=new Label();
       super.visitVarInsn(Opcodes.ALOAD,0);super.visitVarInsn(Opcodes.ILOAD,1);super.visitVarInsn(Opcodes.ILOAD,2);
       super.visitMethodInsn(Opcodes.INVOKESPECIAL,BRIDGE,"museloInputFocusAction","(II)I",false);
       super.visitInsn(Opcodes.DUP);super.visitInsn(Opcodes.ICONST_M1);super.visitJumpInsn(Opcodes.IF_ICMPEQ,original);super.visitInsn(Opcodes.IRETURN);
       super.visitLabel(original);super.visitFrame(Opcodes.F_SAME1,0,null,1,new Object[]{Opcodes.INTEGER});super.visitInsn(Opcodes.POP);
      }
     };
    }
    if(owner.equals(BRIDGE)&&((name.equals("onAccessibilityHoverEvent")&&desc.equals("(Landroid/view/MotionEvent;Z)Z"))||(name.equals("handleTouchExploration")&&desc.equals("(FFZ)V")))){
     return new MethodVisitor(Opcodes.ASM9,out){
      @Override public void visitMethodInsn(int op,String target,String method,String signature,boolean iface){
       super.visitMethodInsn(op,target,method,signature,iface);
       if(target.equals(NODE)&&method.equals(hitTestAccessor())&&signature.equals("(L"+NODE+";[FZ)L"+NODE+";")){
        if(op!=Opcodes.INVOKESTATIC)throw new IllegalStateException("Unexpected hit-test opcode");
        hoverHits[0]++;super.visitVarInsn(Opcodes.ALOAD,0);
        super.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloRetainedHover","(L"+NODE+";L"+BRIDGE+";)L"+NODE+";",false);
       }
      }
     };
    }
    if(owner.equals(BRIDGE)&&name.equals("createAccessibilityNodeInfo")&&desc.equals("(I)L"+INFO+";")){
     matched[0]++;
     return new MethodVisitor(Opcodes.ASM9,out){
      @Override public void visitCode(){
       super.visitCode();Label keep=new Label();
       super.visitVarInsn(Opcodes.ALOAD,0);super.visitVarInsn(Opcodes.ILOAD,1);
       super.visitMethodInsn(Opcodes.INVOKESPECIAL,BRIDGE,"museloRetainedReject","(I)Z",false);super.visitJumpInsn(Opcodes.IFEQ,keep);
       super.visitInsn(Opcodes.ACONST_NULL);super.visitInsn(Opcodes.ARETURN);
       super.visitLabel(keep);super.visitFrame(Opcodes.F_SAME,0,null,0,null);
      }
      @Override public void visitMethodInsn(int op,String target,String method,String signature,boolean iface){
       if(target.equals(INFO)&&method.equals("addAction")&&signature.equals("(L"+INFO+"$AccessibilityAction;)V")){
        if(op!=Opcodes.INVOKEVIRTUAL)throw new IllegalStateException("Unexpected accessibility action opcode");focusActions[0]++;
        super.visitVarInsn(Opcodes.ALOAD,2);super.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloInputFocusPublicAction","(L"+INFO+";L"+INFO+"$AccessibilityAction;L"+NODE+";)V",false);return;
       }
       if(target.equals(INFO)&&method.equals("addChild")&&signature.equals("(Landroid/view/View;I)V")){
        if(op!=Opcodes.INVOKEVIRTUAL)throw new IllegalStateException("Unexpected child opcode");
        childEdges[0]++;super.visitVarInsn(Opcodes.ALOAD,0);
        super.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloRetainedAddChild","(L"+INFO+";Landroid/view/View;IL"+BRIDGE+";)V",false);return;
       }
       if(target.equals(INFO)&&method.equals("setImportantForAccessibility")&&signature.equals("(Z)V")){
        if(op!=Opcodes.INVOKEVIRTUAL)throw new IllegalStateException("Unexpected importance opcode");
        importance[0]++;super.visitVarInsn(Opcodes.ALOAD,0);super.visitVarInsn(Opcodes.ILOAD,1);
        super.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloRetainedSetImportant","(L"+INFO+";ZL"+BRIDGE+";I)V",false);return;
       }
       if(target.equals(INFO)&&method.equals("setTextSelection")&&signature.equals("(II)V")){
        if(op!=Opcodes.INVOKEVIRTUAL)throw new IllegalStateException("Unexpected selection setter opcode");
        selections[0]++;
        // The original unique setter is before hint adaptation and runs on API21+.
        // Pass the actual SemanticsNode: displayed hint is not the real text buffer.
        super.visitVarInsn(Opcodes.ALOAD,2);
        super.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloSetInputSelection","(L"+INFO+";IIL"+NODE+";)V",false);
        return;
       }
       if(target.equals(INFO)&&method.equals("setViewIdResourceName")&&signature.equals("(Ljava/lang/String;)V")){
        if(op!=Opcodes.INVOKEVIRTUAL)throw new IllegalStateException("Unexpected view-id setter opcode");
        publicIds[0]++;super.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloPublicInputViewId","(Ljava/lang/String;)Ljava/lang/String;",false);
       }
       if(target.equals(INFO)&&method.equals("setEditable")&&signature.equals("(Z)V")){
        if(op!=Opcodes.INVOKEVIRTUAL)throw new IllegalStateException("Unexpected editable setter opcode");
        inputTypes[0]++;super.visitInsn(Opcodes.DUP2);
        super.visitMethodInsn(op,target,method,signature,iface);super.visitInsn(Opcodes.POP);
        super.visitVarInsn(Opcodes.ALOAD,2);
        nodeIdentifier(mv);
        super.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloSetPlainInputType","(L"+INFO+";Ljava/lang/String;)V",false);return;
       }
       boolean adapt=target.equals(INFO)&&method.equals("setHintText")&&signature.equals("(Ljava/lang/CharSequence;)V");
       if(adapt){returns[0]++;super.visitInsn(Opcodes.DUP2);}
       super.visitMethodInsn(op,target,method,signature,iface);
       if(adapt){
        super.visitInsn(Opcodes.POP);
        // Both admitted original debug/release methods bind SemanticsNode to local2.
        // Full raw-class hashes and incoming stream equality guard this placement.
        super.visitVarInsn(Opcodes.ALOAD,2);
        nodeIdentifier(mv);
        super.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloAdaptInputHint","(L"+INFO+";Ljava/lang/String;)L"+INFO+";",false);super.visitInsn(Opcodes.POP);
       }
      }
     };
    }
    return out;
   }
   @Override public void visitEnd(){
    if(matched[0]!=1||collisions[0]!=0)throw new IllegalStateException("Unsupported pinned bridge "+owner+" matched="+matched[0]+" collisions="+collisions[0]);
    emitHintIdentifierHelper(writer,owner);
    emitRetainedHelpers(writer,owner.equals(NODE));
    if(owner.equals(BRIDGE)){
     int moved=modern()?0:1; // 3.47: these node-info sites live in BaseRoleConfigurator
     if(inputTypes[0]!=moved)throw new IllegalStateException("Textfield editable setter drift: "+inputTypes[0]);
     emitInputTypeHelper(writer);
     if(setTexts[0]!=1||setTextArgs[0]!=1||setTextReturns[0]!=1)throw new IllegalStateException("Set-text method shape drift");
     emitSetTextHelpers(writer);
     if(focusActions[0]!=3*moved)throw new IllegalStateException("Focus custom action site drift: "+focusActions[0]);
     if(focusUpdates[0]!=1)throw new IllegalStateException("Focus semantics update site drift: "+focusUpdates[0]);
     writer.visitField(Opcodes.ACC_PRIVATE,"museloInputClearResourceIds","Ljava/util/Set;",null,null).visitEnd();
     if(focusCustomUpdates[0]!=1)throw new IllegalStateException("Focus custom table update site drift: "+focusCustomUpdates[0]);
     emitFocusHelpers(writer);
     if(actions[0]!=1||hoverHits[0]!=2)throw new IllegalStateException("Interaction call count drift: "+actions[0]+"/"+hoverHits[0]);
     if(childEdges[0]!=2||importance[0]!=2)throw new IllegalStateException("Retained bridge call count drift: "+childEdges[0]+"/"+importance[0]);
     if(selections[0]!=moved)throw new IllegalStateException("create node selection setter count drift: "+selections[0]);
     if(publicIds[0]!=2)throw new IllegalStateException("create node view-id setter count drift: "+publicIds[0]);
     if(returns[0]!=moved)throw new IllegalStateException("create node textfield setHintText count drift: "+returns[0]);
     MethodVisitor m=super.visitMethod(shared(),"museloAdaptInputHint","(L"+INFO+";Ljava/lang/String;)L"+INFO+";",null,null);
     m.visitCode();Label done=new Label(),nonempty=new Label(),apply=new Label();
     m.visitVarInsn(Opcodes.ALOAD,0);m.visitJumpInsn(Opcodes.IFNULL,done);
     m.visitFieldInsn(Opcodes.GETSTATIC,"android/os/Build$VERSION","SDK_INT","I");m.visitIntInsn(Opcodes.BIPUSH,28);m.visitJumpInsn(Opcodes.IF_ICMPLT,done);
     m.visitVarInsn(Opcodes.ALOAD,1);m.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloIsInputHint","(Ljava/lang/String;)Z",false);m.visitJumpInsn(Opcodes.IFEQ,done);
     m.visitVarInsn(Opcodes.ALOAD,0);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO,"getHintText","()Ljava/lang/CharSequence;",false);m.visitMethodInsn(Opcodes.INVOKESTATIC,"android/text/TextUtils","isEmpty","(Ljava/lang/CharSequence;)Z",false);m.visitJumpInsn(Opcodes.IFNE,nonempty);
     m.visitVarInsn(Opcodes.ALOAD,0);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO,"getText","()Ljava/lang/CharSequence;",false);m.visitMethodInsn(Opcodes.INVOKESTATIC,"android/text/TextUtils","isEmpty","(Ljava/lang/CharSequence;)Z",false);m.visitJumpInsn(Opcodes.IFEQ,nonempty);
     m.visitVarInsn(Opcodes.ALOAD,0);m.visitVarInsn(Opcodes.ALOAD,0);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO,"getHintText","()Ljava/lang/CharSequence;",false);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO,"setText","(Ljava/lang/CharSequence;)V",false);
     m.visitInsn(Opcodes.ICONST_1);m.visitJumpInsn(Opcodes.GOTO,apply);
     m.visitLabel(nonempty);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitInsn(Opcodes.ICONST_0);
     m.visitLabel(apply);m.visitFrame(Opcodes.F_SAME1,0,null,1,new Object[]{Opcodes.INTEGER});m.visitVarInsn(Opcodes.ALOAD,0);m.visitInsn(Opcodes.SWAP);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO,"setShowingHintText","(Z)V",false);
     m.visitLabel(done);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitVarInsn(Opcodes.ALOAD,0);m.visitInsn(Opcodes.ARETURN);m.visitMaxs(3,2);m.visitEnd();
     MethodVisitor id=super.visitMethod(Opcodes.ACC_PRIVATE|Opcodes.ACC_STATIC,"museloPublicInputViewId","(Ljava/lang/String;)Ljava/lang/String;",null,null);
     id.visitCode();Label unchanged=new Label();
     Label privateId=new Label();
     for(String internal:new String[]{MARKER,TEXT_MARKER,SET_TEXT_MARKER,BLOCKED,CLOSED}){
      id.visitLdcInsn(internal);id.visitVarInsn(Opcodes.ALOAD,0);id.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"java/lang/String","equals","(Ljava/lang/Object;)Z",false);id.visitJumpInsn(Opcodes.IFNE,privateId);
     }
     id.visitJumpInsn(Opcodes.GOTO,unchanged);
     id.visitLabel(privateId);id.visitFrame(Opcodes.F_SAME,0,null,0,null);
     id.visitInsn(Opcodes.ACONST_NULL);id.visitInsn(Opcodes.ARETURN);
     id.visitLabel(unchanged);id.visitFrame(Opcodes.F_SAME,0,null,0,null);id.visitVarInsn(Opcodes.ALOAD,0);id.visitInsn(Opcodes.ARETURN);id.visitMaxs(2,1);id.visitEnd();
     MethodVisitor selection=super.visitMethod(shared(),"museloSetInputSelection","(L"+INFO+";IIL"+NODE+";)V",null,null);
     selection.visitCode();Label originalSelection=new Label();
     selection.visitVarInsn(Opcodes.ALOAD,3);
     nodeIdentifier(selection);
     selection.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloIsInputHint","(Ljava/lang/String;)Z",false);selection.visitJumpInsn(Opcodes.IFEQ,originalSelection);
     selection.visitVarInsn(Opcodes.ALOAD,3);
     nodeValue(selection);
     selection.visitMethodInsn(Opcodes.INVOKESTATIC,"android/text/TextUtils","isEmpty","(Ljava/lang/CharSequence;)Z",false);selection.visitJumpInsn(Opcodes.IFEQ,originalSelection);
     // Android View skips this public setter for a null/empty iterable buffer.
     // Leave the fresh NodeInfo defaults intact; never change semantics/IME selection.
     selection.visitInsn(Opcodes.RETURN);
     selection.visitLabel(originalSelection);selection.visitFrame(Opcodes.F_SAME,0,null,0,null);
     selection.visitVarInsn(Opcodes.ALOAD,0);selection.visitVarInsn(Opcodes.ILOAD,1);selection.visitVarInsn(Opcodes.ILOAD,2);
     selection.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO,"setTextSelection","(II)V",false);
     selection.visitInsn(Opcodes.RETURN);selection.visitMaxs(3,4);selection.visitEnd();
    }super.visitEnd();
   }
  },0);
  return writer.toByteArray();
 }

 static MethodVisitor helper(ClassVisitor cv,int flags,String name,String desc){
  MethodVisitor m=cv.visitMethod(flags,name,desc,null,null);m.visitCode();return m;
 }
 static void end(MethodVisitor m){m.visitMaxs(8,8);m.visitEnd();}
 static void mode(MethodVisitor m,int local){
  m.visitVarInsn(Opcodes.ALOAD,local);m.visitFieldInsn(Opcodes.GETFIELD,BRIDGE,"rootAccessibilityView","Landroid/view/View;");
  m.visitMethodInsn(Opcodes.INVOKESTATIC,RETAINED,"requestMode","(Landroid/view/View;)I",false);
 }
 static void emitRetainedHelpers(ClassVisitor cv,boolean node){
  if(node){
   MethodVisitor m=helper(cv,Opcodes.ACC_PUBLIC|Opcodes.ACC_STATIC,"museloRetainedBlocked","(L"+NODE+";)Z");
   Label loop=new Label(),yes=new Label(),no=new Label();
   m.visitLabel(loop);m.visitFrame(Opcodes.F_SAME,0,null,0,null);
   m.visitVarInsn(Opcodes.ALOAD,0);m.visitJumpInsn(Opcodes.IFNULL,no);
   m.visitLdcInsn(BLOCKED);m.visitVarInsn(Opcodes.ALOAD,0);m.visitFieldInsn(Opcodes.GETFIELD,NODE,"identifier","Ljava/lang/String;");
   m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"java/lang/String","equals","(Ljava/lang/Object;)Z",false);m.visitJumpInsn(Opcodes.IFNE,yes);
   m.visitVarInsn(Opcodes.ALOAD,0);m.visitFieldInsn(Opcodes.GETFIELD,NODE,"parent","L"+NODE+";");m.visitVarInsn(Opcodes.ASTORE,0);m.visitJumpInsn(Opcodes.GOTO,loop);
   m.visitLabel(yes);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitInsn(Opcodes.ICONST_1);m.visitInsn(Opcodes.IRETURN);
   m.visitLabel(no);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitInsn(Opcodes.ICONST_0);m.visitInsn(Opcodes.IRETURN);end(m);return;
  }
  MethodVisitor m=helper(cv,Opcodes.ACC_PRIVATE,"museloRetainedBlocked","(I)Z");
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitFieldInsn(Opcodes.GETFIELD,BRIDGE,"flutterSemanticsTree","Ljava/util/Map;");
  m.visitVarInsn(Opcodes.ILOAD,1);m.visitMethodInsn(Opcodes.INVOKESTATIC,"java/lang/Integer","valueOf","(I)Ljava/lang/Integer;",false);
  m.visitMethodInsn(Opcodes.INVOKEINTERFACE,"java/util/Map","get","(Ljava/lang/Object;)Ljava/lang/Object;",true);m.visitTypeInsn(Opcodes.CHECKCAST,NODE);
  m.visitMethodInsn(Opcodes.INVOKESTATIC,NODE,"museloRetainedBlocked","(L"+NODE+";)Z",false);m.visitInsn(Opcodes.IRETURN);end(m);
  m=helper(cv,Opcodes.ACC_PRIVATE,"museloRetainedHide","(I)Z");Label visible=new Label(),blocked=new Label();
  mode(m,0);m.visitInsn(Opcodes.ICONST_3);m.visitJumpInsn(Opcodes.IF_ICMPEQ,blocked);
  mode(m,0);m.visitInsn(Opcodes.ICONST_1);m.visitJumpInsn(Opcodes.IF_ICMPNE,visible);
  m.visitLabel(blocked);m.visitFrame(Opcodes.F_SAME,0,null,0,null);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitVarInsn(Opcodes.ILOAD,1);m.visitMethodInsn(Opcodes.INVOKESPECIAL,BRIDGE,"museloRetainedBlocked","(I)Z",false);m.visitInsn(Opcodes.IRETURN);
  m.visitLabel(visible);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitInsn(Opcodes.ICONST_0);m.visitInsn(Opcodes.IRETURN);end(m);
  // Native known-ID/actions are filtered from API23. A revoked retained tree is
  // absent in Dart fallback on every SDK and for INCLUDE requests as well.
  m=helper(cv,Opcodes.ACC_PRIVATE,"museloRetainedReject","(I)Z");Label rejectCheck=new Label(),allow=new Label();
  mode(m,0);m.visitInsn(Opcodes.ICONST_3);m.visitJumpInsn(Opcodes.IF_ICMPEQ,rejectCheck);
  m.visitFieldInsn(Opcodes.GETSTATIC,"android/os/Build$VERSION","SDK_INT","I");m.visitIntInsn(Opcodes.BIPUSH,23);m.visitJumpInsn(Opcodes.IF_ICMPLT,allow);
  m.visitLabel(rejectCheck);m.visitFrame(Opcodes.F_SAME,0,null,0,null);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitVarInsn(Opcodes.ILOAD,1);m.visitMethodInsn(Opcodes.INVOKESPECIAL,BRIDGE,"museloRetainedHide","(I)Z",false);m.visitInsn(Opcodes.IRETURN);
  m.visitLabel(allow);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitInsn(Opcodes.ICONST_0);m.visitInsn(Opcodes.IRETURN);end(m);
  // Native NO_HIDE_DESCENDANTS skips the body for pointer hover on all supported
  // SDKs. Only explicit, proven app roots get this retained-body adaptation.
  m=helper(cv,Opcodes.ACC_PRIVATE|Opcodes.ACC_STATIC,"museloRetainedHover","(L"+NODE+";L"+BRIDGE+";)L"+NODE+";");Label hoverKeep=new Label();
  mode(m,1);m.visitJumpInsn(Opcodes.IFEQ,hoverKeep);
  m.visitVarInsn(Opcodes.ALOAD,0);
  m.visitMethodInsn(Opcodes.INVOKESTATIC,NODE,"museloRetainedBlocked","(L"+NODE+";)Z",false);m.visitJumpInsn(Opcodes.IFEQ,hoverKeep);
  m.visitInsn(Opcodes.ACONST_NULL);m.visitInsn(Opcodes.ARETURN);
  m.visitLabel(hoverKeep);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitVarInsn(Opcodes.ALOAD,0);m.visitInsn(Opcodes.ARETURN);end(m);
  m=helper(cv,Opcodes.ACC_PRIVATE|Opcodes.ACC_STATIC,"museloRetainedAddChild","(L"+INFO+";Landroid/view/View;IL"+BRIDGE+";)V");Label add=new Label();
  m.visitVarInsn(Opcodes.ALOAD,3);m.visitVarInsn(Opcodes.ILOAD,2);m.visitMethodInsn(Opcodes.INVOKESPECIAL,BRIDGE,"museloRetainedHide","(I)Z",false);m.visitJumpInsn(Opcodes.IFEQ,add);m.visitInsn(Opcodes.RETURN);
  m.visitLabel(add);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitVarInsn(Opcodes.ALOAD,0);m.visitVarInsn(Opcodes.ALOAD,1);m.visitVarInsn(Opcodes.ILOAD,2);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO,"addChild","(Landroid/view/View;I)V",false);m.visitInsn(Opcodes.RETURN);end(m);
  m=helper(cv,Opcodes.ACC_PRIVATE|Opcodes.ACC_STATIC,"museloRetainedSetImportant","(L"+INFO+";ZL"+BRIDGE+";I)V");Label original=new Label();
  mode(m,2);m.visitJumpInsn(Opcodes.IFEQ,original);
  m.visitVarInsn(Opcodes.ALOAD,2);m.visitVarInsn(Opcodes.ILOAD,3);m.visitMethodInsn(Opcodes.INVOKESPECIAL,BRIDGE,"museloRetainedBlocked","(I)Z",false);m.visitJumpInsn(Opcodes.IFEQ,original);m.visitInsn(Opcodes.ICONST_0);m.visitVarInsn(Opcodes.ISTORE,1);
  m.visitLabel(original);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitVarInsn(Opcodes.ALOAD,0);m.visitVarInsn(Opcodes.ILOAD,1);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO,"setImportantForAccessibility","(Z)V",false);m.visitInsn(Opcodes.RETURN);end(m);
 }
 static void emitHintIdentifierHelper(ClassVisitor cv,String owner){
  MethodVisitor m=helper(cv,Opcodes.ACC_PRIVATE|Opcodes.ACC_STATIC,"museloIsInputHint","(Ljava/lang/String;)Z");Label yes=new Label();
  for(String marker:new String[]{MARKER,TEXT_MARKER,SET_TEXT_MARKER}){
   m.visitLdcInsn(marker);m.visitVarInsn(Opcodes.ALOAD,0);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"java/lang/String","equals","(Ljava/lang/Object;)Z",false);m.visitJumpInsn(Opcodes.IFNE,yes);
  }
  m.visitInsn(Opcodes.ICONST_0);m.visitInsn(Opcodes.IRETURN);
  m.visitLabel(yes);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitInsn(Opcodes.ICONST_1);m.visitInsn(Opcodes.IRETURN);end(m);
 }
 static void emitInputTypeHelper(ClassVisitor cv){
  MethodVisitor m=helper(cv,shared(),"museloSetPlainInputType","(L"+INFO+";Ljava/lang/String;)V");Label done=new Label();
  m.visitVarInsn(Opcodes.ALOAD,1);m.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloIsPlainInputIdentifier","(Ljava/lang/String;)Z",false);m.visitJumpInsn(Opcodes.IFEQ,done);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO,"isPassword","()Z",false);m.visitJumpInsn(Opcodes.IFNE,done);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitInsn(Opcodes.ICONST_1);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO,"setInputType","(I)V",false);
  // Focus metadata is already set at the unique setEditable call site. A blurred
  // merged Flutter editor can omit custom IDs; original FOCUS is still advertised
  // and remains a controlled no-op. CLEAR_FOCUS still requires its real consumer.
  m.visitLdcInsn(SET_TEXT_MARKER);m.visitVarInsn(Opcodes.ALOAD,1);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"java/lang/String","equals","(Ljava/lang/Object;)Z",false);m.visitJumpInsn(Opcodes.IFEQ,done);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO,"isFocused","()Z",false);m.visitJumpInsn(Opcodes.IFNE,done);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitInsn(Opcodes.ICONST_1);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO,"addAction","(I)V",false);
  m.visitLabel(done);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitInsn(Opcodes.RETURN);end(m);
 }
 static void emitSetTextHelpers(ClassVisitor cv){
  MethodVisitor m=helper(cv,Opcodes.ACC_PRIVATE|Opcodes.ACC_STATIC,"museloIsPlainInputIdentifier","(Ljava/lang/String;)Z");Label yes=new Label();
  for(String marker:new String[]{TEXT_MARKER,SET_TEXT_MARKER}){m.visitLdcInsn(marker);m.visitVarInsn(Opcodes.ALOAD,0);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"java/lang/String","equals","(Ljava/lang/Object;)Z",false);m.visitJumpInsn(Opcodes.IFNE,yes);}
  m.visitInsn(Opcodes.ICONST_0);m.visitInsn(Opcodes.IRETURN);m.visitLabel(yes);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitInsn(Opcodes.ICONST_1);m.visitInsn(Opcodes.IRETURN);end(m);
  m=helper(cv,Opcodes.ACC_PRIVATE|Opcodes.ACC_STATIC,"museloSetTextArgument","(Landroid/os/Bundle;Ljava/lang/String;L"+NODE+";)Ljava/lang/String;");Label original=new Label(),present=new Label();
  m.visitLdcInsn(SET_TEXT_MARKER);m.visitVarInsn(Opcodes.ALOAD,2);nodeIdentifier(m);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"java/lang/String","equals","(Ljava/lang/Object;)Z",false);m.visitJumpInsn(Opcodes.IFEQ,original);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitVarInsn(Opcodes.ALOAD,1);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"android/os/Bundle","getCharSequence","(Ljava/lang/String;)Ljava/lang/CharSequence;",false);m.visitVarInsn(Opcodes.ASTORE,3);
  m.visitVarInsn(Opcodes.ALOAD,3);m.visitJumpInsn(Opcodes.IFNONNULL,present);m.visitLdcInsn("");m.visitInsn(Opcodes.ARETURN);
  m.visitLabel(present);m.visitFrame(Opcodes.F_APPEND,1,new Object[]{"java/lang/CharSequence"},0,null);m.visitVarInsn(Opcodes.ALOAD,3);m.visitMethodInsn(Opcodes.INVOKEINTERFACE,"java/lang/CharSequence","toString","()Ljava/lang/String;",true);m.visitInsn(Opcodes.ARETURN);
  m.visitLabel(original);m.visitFrame(Opcodes.F_CHOP,1,null,0,null);m.visitVarInsn(Opcodes.ALOAD,0);m.visitVarInsn(Opcodes.ALOAD,1);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"android/os/Bundle","getString","(Ljava/lang/String;)Ljava/lang/String;",false);m.visitInsn(Opcodes.ARETURN);end(m);
  m=helper(cv,Opcodes.ACC_PRIVATE|Opcodes.ACC_STATIC,"museloSetTextSelection","(L"+NODE+";Ljava/lang/String;)V");Label done=new Label();
  m.visitLdcInsn(SET_TEXT_MARKER);m.visitVarInsn(Opcodes.ALOAD,0);nodeIdentifier(m);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"java/lang/String","equals","(Ljava/lang/Object;)Z",false);m.visitJumpInsn(Opcodes.IFEQ,done);
  for(boolean base:new boolean[]{true,false}){m.visitVarInsn(Opcodes.ALOAD,0);m.visitVarInsn(Opcodes.ALOAD,1);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"java/lang/String","length","()I",false);nodeSetSelection(m,base);m.visitInsn(Opcodes.POP);}
  m.visitLabel(done);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitInsn(Opcodes.RETURN);end(m);
 }
 static void emitFocusHelpers(ClassVisitor cv){
  MethodVisitor m=helper(cv,shared(),"museloInputFocusPublicAction","(L"+INFO+";L"+INFO+"$AccessibilityAction;L"+NODE+";)V");
  Label original=new Label(),blurred=new Label(),publish=new Label();
  m.visitLdcInsn(SET_TEXT_MARKER);m.visitVarInsn(Opcodes.ALOAD,2);nodeIdentifier(m);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"java/lang/String","equals","(Ljava/lang/Object;)Z",false);m.visitJumpInsn(Opcodes.IFEQ,original);
  m.visitLdcInsn(CLEAR_LABEL);m.visitVarInsn(Opcodes.ALOAD,1);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO+"$AccessibilityAction","getLabel","()Ljava/lang/CharSequence;",false);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"java/lang/String","equals","(Ljava/lang/Object;)Z",false);m.visitJumpInsn(Opcodes.IFEQ,original);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO,"isFocused","()Z",false);m.visitJumpInsn(Opcodes.IFEQ,blurred);
  m.visitInsn(Opcodes.ICONST_2);m.visitJumpInsn(Opcodes.GOTO,publish);
  m.visitLabel(blurred);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitInsn(Opcodes.ICONST_1);
  m.visitLabel(publish);m.visitFrame(Opcodes.F_SAME1,0,null,1,new Object[]{Opcodes.INTEGER});m.visitVarInsn(Opcodes.ALOAD,0);m.visitInsn(Opcodes.SWAP);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO,"addAction","(I)V",false);m.visitInsn(Opcodes.RETURN);
  m.visitLabel(original);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitVarInsn(Opcodes.ALOAD,0);m.visitVarInsn(Opcodes.ALOAD,1);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,INFO,"addAction","(L"+INFO+"$AccessibilityAction;)V",false);m.visitInsn(Opcodes.RETURN);end(m);

  m=helper(cv,Opcodes.ACC_PRIVATE|Opcodes.ACC_STATIC,"museloInputClearAction","(L"+NODE+";)L"+CUSTOM+";");Label none=new Label(),loop=new Label(),found=new Label();
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitJumpInsn(Opcodes.IFNULL,none);
  m.visitVarInsn(Opcodes.ALOAD,0);nodeCustomActions(m);m.visitVarInsn(Opcodes.ASTORE,1);m.visitVarInsn(Opcodes.ALOAD,1);m.visitJumpInsn(Opcodes.IFNULL,none);
  m.visitVarInsn(Opcodes.ALOAD,1);m.visitMethodInsn(Opcodes.INVOKEINTERFACE,"java/util/List","iterator","()Ljava/util/Iterator;",true);m.visitVarInsn(Opcodes.ASTORE,2);
  m.visitLabel(loop);m.visitFrame(Opcodes.F_FULL,3,new Object[]{NODE,"java/util/List","java/util/Iterator"},0,null);
  m.visitVarInsn(Opcodes.ALOAD,2);m.visitMethodInsn(Opcodes.INVOKEINTERFACE,"java/util/Iterator","hasNext","()Z",true);m.visitJumpInsn(Opcodes.IFEQ,none);
  m.visitVarInsn(Opcodes.ALOAD,2);m.visitMethodInsn(Opcodes.INVOKEINTERFACE,"java/util/Iterator","next","()Ljava/lang/Object;",true);m.visitTypeInsn(Opcodes.CHECKCAST,CUSTOM);m.visitVarInsn(Opcodes.ASTORE,3);
  m.visitLdcInsn(CLEAR_LABEL);m.visitVarInsn(Opcodes.ALOAD,3);customLabel(m);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"java/lang/String","equals","(Ljava/lang/Object;)Z",false);m.visitJumpInsn(Opcodes.IFNE,found);m.visitJumpInsn(Opcodes.GOTO,loop);
  m.visitLabel(found);m.visitFrame(Opcodes.F_FULL,4,new Object[]{NODE,"java/util/List","java/util/Iterator",CUSTOM},0,null);m.visitVarInsn(Opcodes.ALOAD,3);m.visitInsn(Opcodes.ARETURN);
  m.visitLabel(none);m.visitFrame(Opcodes.F_FULL,1,new Object[]{NODE},0,null);m.visitInsn(Opcodes.ACONST_NULL);m.visitInsn(Opcodes.ARETURN);end(m);

  // Record ownership when actual semantics arrive, before a caller can remove
  // the callback or change the marker. An unrelated action with the same label
  // outside this scope is not reserved. IDs owned by this private callback stay
  // private for this bridge's lifetime, including after node/consumer removal.
  m=helper(cv,Opcodes.ACC_PRIVATE,"museloInputFocusUpdate","(L"+NODE+";)V");Label updateDone=new Label(),remembered=new Label(),checkFocus=new Label();
  m.visitLdcInsn(SET_TEXT_MARKER);m.visitVarInsn(Opcodes.ALOAD,1);nodeIdentifier(m);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"java/lang/String","equals","(Ljava/lang/Object;)Z",false);m.visitJumpInsn(Opcodes.IFEQ,updateDone);
  m.visitVarInsn(Opcodes.ALOAD,1);m.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloInputClearAction","(L"+NODE+";)L"+CUSTOM+";",false);m.visitVarInsn(Opcodes.ASTORE,2);m.visitVarInsn(Opcodes.ALOAD,2);m.visitJumpInsn(Opcodes.IFNULL,checkFocus);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitFieldInsn(Opcodes.GETFIELD,BRIDGE,"museloInputClearResourceIds","Ljava/util/Set;");m.visitJumpInsn(Opcodes.IFNONNULL,remembered);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitTypeInsn(Opcodes.NEW,"java/util/HashSet");m.visitInsn(Opcodes.DUP);m.visitMethodInsn(Opcodes.INVOKESPECIAL,"java/util/HashSet","<init>","()V",false);m.visitFieldInsn(Opcodes.PUTFIELD,BRIDGE,"museloInputClearResourceIds","Ljava/util/Set;");
  m.visitLabel(remembered);m.visitFrame(Opcodes.F_FULL,3,new Object[]{BRIDGE,NODE,CUSTOM},0,null);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitFieldInsn(Opcodes.GETFIELD,BRIDGE,"museloInputClearResourceIds","Ljava/util/Set;");m.visitVarInsn(Opcodes.ALOAD,2);customResourceId(m);m.visitMethodInsn(Opcodes.INVOKESTATIC,"java/lang/Integer","valueOf","(I)Ljava/lang/Integer;",false);m.visitMethodInsn(Opcodes.INVOKEINTERFACE,"java/util/Set","add","(Ljava/lang/Object;)Z",true);m.visitInsn(Opcodes.POP);
  m.visitLabel(checkFocus);m.visitFrame(Opcodes.F_FULL,3,new Object[]{BRIDGE,NODE,CUSTOM},0,null);
  m.visitVarInsn(Opcodes.ALOAD,1);m.visitFieldInsn(Opcodes.GETSTATIC,BRIDGE+"$Flag","IS_FOCUSED","L"+BRIDGE+"$Flag;");nodeHasFlag(m);m.visitJumpInsn(Opcodes.IFNE,updateDone);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitFieldInsn(Opcodes.GETFIELD,BRIDGE,"inputFocusedSemanticsNode","L"+NODE+";");m.visitVarInsn(Opcodes.ALOAD,1);m.visitJumpInsn(Opcodes.IF_ACMPNE,updateDone);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitInsn(Opcodes.ACONST_NULL);m.visitFieldInsn(Opcodes.PUTFIELD,BRIDGE,"inputFocusedSemanticsNode","L"+NODE+";");
  m.visitLabel(updateDone);m.visitFrame(Opcodes.F_FULL,2,new Object[]{BRIDGE,NODE},0,null);m.visitInsn(Opcodes.RETURN);end(m);

  // Custom metadata can be delivered after the node payload. Observe that
  // arrival too, so private ownership does not depend on callback order.
  m=helper(cv,Opcodes.ACC_PRIVATE,"museloInputFocusCustomUpdate","()V");Label customLoop=new Label(),customDone=new Label();
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitFieldInsn(Opcodes.GETFIELD,BRIDGE,"flutterSemanticsTree","Ljava/util/Map;");m.visitMethodInsn(Opcodes.INVOKEINTERFACE,"java/util/Map","values","()Ljava/util/Collection;",true);m.visitMethodInsn(Opcodes.INVOKEINTERFACE,"java/util/Collection","iterator","()Ljava/util/Iterator;",true);m.visitVarInsn(Opcodes.ASTORE,1);
  m.visitLabel(customLoop);m.visitFrame(Opcodes.F_APPEND,1,new Object[]{"java/util/Iterator"},0,null);m.visitVarInsn(Opcodes.ALOAD,1);m.visitMethodInsn(Opcodes.INVOKEINTERFACE,"java/util/Iterator","hasNext","()Z",true);m.visitJumpInsn(Opcodes.IFEQ,customDone);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitVarInsn(Opcodes.ALOAD,1);m.visitMethodInsn(Opcodes.INVOKEINTERFACE,"java/util/Iterator","next","()Ljava/lang/Object;",true);m.visitTypeInsn(Opcodes.CHECKCAST,NODE);m.visitMethodInsn(Opcodes.INVOKESPECIAL,BRIDGE,"museloInputFocusUpdate","(L"+NODE+";)V",false);m.visitJumpInsn(Opcodes.GOTO,customLoop);
  m.visitLabel(customDone);m.visitFrame(Opcodes.F_SAME,0,null,0,null);m.visitInsn(Opcodes.RETURN);end(m);

  m=helper(cv,Opcodes.ACC_PRIVATE,"museloInputFocusAction","(II)I");Label other=new Label(),reject=new Label(),notPrivate=new Label();
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitFieldInsn(Opcodes.GETFIELD,BRIDGE,"museloInputClearResourceIds","Ljava/util/Set;");m.visitJumpInsn(Opcodes.IFNULL,notPrivate);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitFieldInsn(Opcodes.GETFIELD,BRIDGE,"museloInputClearResourceIds","Ljava/util/Set;");m.visitVarInsn(Opcodes.ILOAD,2);m.visitMethodInsn(Opcodes.INVOKESTATIC,"java/lang/Integer","valueOf","(I)Ljava/lang/Integer;",false);m.visitMethodInsn(Opcodes.INVOKEINTERFACE,"java/util/Set","contains","(Ljava/lang/Object;)Z",true);m.visitJumpInsn(Opcodes.IFNE,reject);
  m.visitLabel(notPrivate);m.visitFrame(Opcodes.F_SAME,0,null,0,null);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitFieldInsn(Opcodes.GETFIELD,BRIDGE,"flutterSemanticsTree","Ljava/util/Map;");m.visitVarInsn(Opcodes.ILOAD,1);m.visitMethodInsn(Opcodes.INVOKESTATIC,"java/lang/Integer","valueOf","(I)Ljava/lang/Integer;",false);m.visitMethodInsn(Opcodes.INVOKEINTERFACE,"java/util/Map","get","(Ljava/lang/Object;)Ljava/lang/Object;",true);m.visitTypeInsn(Opcodes.CHECKCAST,NODE);m.visitVarInsn(Opcodes.ASTORE,3);m.visitVarInsn(Opcodes.ALOAD,3);m.visitJumpInsn(Opcodes.IFNULL,other);
  m.visitLdcInsn(SET_TEXT_MARKER);m.visitVarInsn(Opcodes.ALOAD,3);nodeIdentifier(m);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"java/lang/String","equals","(Ljava/lang/Object;)Z",false);m.visitJumpInsn(Opcodes.IFEQ,other);
  // Reject the globally registered private resource when routed to a scoped
  // input even if that node never contained its consumer. Remember this private
  // route so changing/removing the marker cannot revive a rejected resource.
  Label notScopedPrivate=new Label(),privateSetReady=new Label();
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitFieldInsn(Opcodes.GETFIELD,BRIDGE,"customAccessibilityActions","Ljava/util/Map;");m.visitVarInsn(Opcodes.ILOAD,2);m.visitFieldInsn(Opcodes.GETSTATIC,BRIDGE,"FIRST_RESOURCE_ID","I");m.visitInsn(Opcodes.ISUB);m.visitMethodInsn(Opcodes.INVOKESTATIC,"java/lang/Integer","valueOf","(I)Ljava/lang/Integer;",false);m.visitMethodInsn(Opcodes.INVOKEINTERFACE,"java/util/Map","get","(Ljava/lang/Object;)Ljava/lang/Object;",true);m.visitTypeInsn(Opcodes.CHECKCAST,CUSTOM);m.visitVarInsn(Opcodes.ASTORE,4);m.visitVarInsn(Opcodes.ALOAD,4);m.visitJumpInsn(Opcodes.IFNULL,notScopedPrivate);
  m.visitLdcInsn(CLEAR_LABEL);m.visitVarInsn(Opcodes.ALOAD,4);customLabel(m);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"java/lang/String","equals","(Ljava/lang/Object;)Z",false);m.visitJumpInsn(Opcodes.IFEQ,notScopedPrivate);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitFieldInsn(Opcodes.GETFIELD,BRIDGE,"museloInputClearResourceIds","Ljava/util/Set;");m.visitJumpInsn(Opcodes.IFNONNULL,privateSetReady);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitTypeInsn(Opcodes.NEW,"java/util/HashSet");m.visitInsn(Opcodes.DUP);m.visitMethodInsn(Opcodes.INVOKESPECIAL,"java/util/HashSet","<init>","()V",false);m.visitFieldInsn(Opcodes.PUTFIELD,BRIDGE,"museloInputClearResourceIds","Ljava/util/Set;");
  m.visitLabel(privateSetReady);m.visitFrame(Opcodes.F_FULL,5,new Object[]{BRIDGE,Opcodes.INTEGER,Opcodes.INTEGER,NODE,CUSTOM},0,null);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitFieldInsn(Opcodes.GETFIELD,BRIDGE,"museloInputClearResourceIds","Ljava/util/Set;");m.visitVarInsn(Opcodes.ILOAD,2);m.visitMethodInsn(Opcodes.INVOKESTATIC,"java/lang/Integer","valueOf","(I)Ljava/lang/Integer;",false);m.visitMethodInsn(Opcodes.INVOKEINTERFACE,"java/util/Set","add","(Ljava/lang/Object;)Z",true);m.visitInsn(Opcodes.POP);m.visitJumpInsn(Opcodes.GOTO,reject);
  m.visitLabel(notScopedPrivate);m.visitFrame(Opcodes.F_FULL,4,new Object[]{BRIDGE,Opcodes.INTEGER,Opcodes.INTEGER,NODE},0,null);
  // Preserve original controlled FOCUS false; only CLEAR_FOCUS can proceed.
  m.visitVarInsn(Opcodes.ILOAD,2);m.visitInsn(Opcodes.ICONST_1);m.visitJumpInsn(Opcodes.IF_ICMPEQ,reject);
  m.visitVarInsn(Opcodes.ILOAD,2);m.visitInsn(Opcodes.ICONST_2);m.visitJumpInsn(Opcodes.IF_ICMPNE,other);
  m.visitVarInsn(Opcodes.ALOAD,3);m.visitMethodInsn(Opcodes.INVOKESTATIC,BRIDGE,"museloInputClearAction","(L"+NODE+";)L"+CUSTOM+";",false);m.visitVarInsn(Opcodes.ASTORE,4);m.visitVarInsn(Opcodes.ALOAD,4);m.visitJumpInsn(Opcodes.IFNULL,reject);
  m.visitVarInsn(Opcodes.ALOAD,3);m.visitFieldInsn(Opcodes.GETSTATIC,BRIDGE+"$Flag","IS_FOCUSED","L"+BRIDGE+"$Flag;");nodeHasFlag(m);m.visitJumpInsn(Opcodes.IFEQ,reject);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitFieldInsn(Opcodes.GETFIELD,BRIDGE,"inputFocusedSemanticsNode","L"+NODE+";");m.visitVarInsn(Opcodes.ALOAD,3);m.visitJumpInsn(Opcodes.IF_ACMPNE,reject);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitFieldInsn(Opcodes.GETFIELD,BRIDGE,"accessibilityChannel","Lio/flutter/embedding/engine/systemchannels/AccessibilityChannel;");m.visitVarInsn(Opcodes.ILOAD,1);m.visitFieldInsn(Opcodes.GETSTATIC,BRIDGE+"$Action","CUSTOM_ACTION","L"+BRIDGE+"$Action;");m.visitVarInsn(Opcodes.ALOAD,4);customId(m);m.visitMethodInsn(Opcodes.INVOKESTATIC,"java/lang/Integer","valueOf","(I)Ljava/lang/Integer;",false);m.visitMethodInsn(Opcodes.INVOKEVIRTUAL,"io/flutter/embedding/engine/systemchannels/AccessibilityChannel","dispatchSemanticsAction","(IL"+BRIDGE+"$Action;Ljava/lang/Object;)V",false);
  m.visitVarInsn(Opcodes.ALOAD,0);m.visitInsn(Opcodes.ACONST_NULL);m.visitFieldInsn(Opcodes.PUTFIELD,BRIDGE,"inputFocusedSemanticsNode","L"+NODE+";");m.visitInsn(Opcodes.ICONST_1);m.visitInsn(Opcodes.IRETURN);
  m.visitLabel(reject);m.visitFrame(Opcodes.F_FULL,3,new Object[]{BRIDGE,Opcodes.INTEGER,Opcodes.INTEGER},0,null);m.visitInsn(Opcodes.ICONST_0);m.visitInsn(Opcodes.IRETURN);
  m.visitLabel(other);m.visitFrame(Opcodes.F_FULL,3,new Object[]{BRIDGE,Opcodes.INTEGER,Opcodes.INTEGER},0,null);m.visitInsn(Opcodes.ICONST_M1);m.visitInsn(Opcodes.IRETURN);end(m);

 }
 public static void main(String[]args)throws Exception{
  int patched=0;
  try(JarFile input=new JarFile(args[0]);JarOutputStream output=new JarOutputStream(Files.newOutputStream(Path.of(args[1])))){
   var entries=input.entries();while(entries.hasMoreElements()){
    var e=entries.nextElement();byte[] bytes=input.getInputStream(e).readAllBytes();String name=e.getName();
    if(name.equals(BRIDGE+".class")||name.equals(NODE+".class")||name.equals(ROLE+".class")){bytes=transform(name.substring(0,name.length()-6),bytes);patched++;}
    output.putNextEntry(new JarEntry(name));output.write(bytes);output.closeEntry();
   }
  }if(patched!=2&&patched!=3)throw new IllegalStateException("Expected two (3.32.8) or three (3.47) embedding classes, got "+patched);System.out.println("Patched actual cached embedding classes: "+patched);
 }
}
