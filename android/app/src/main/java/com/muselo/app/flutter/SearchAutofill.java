package com.muselo.app.flutter;

import android.os.Build;
import android.view.View;
import android.view.ViewStructure;

/** Translate the search client's private marker into native metadata, not service hints. */
public final class SearchAutofill {
  private SearchAutofill() {}
  public static void applyHints(ViewStructure node, String[] hints) {
    if (hints.length == 1 && "muselo.home.search.nativeEditText".equals(hints[0])) {
      node.setClassName("android.widget.EditText");
      if (Build.VERSION.SDK_INT >= 28) node.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
    } else {
      node.setAutofillHints(hints);
    }
  }
}
