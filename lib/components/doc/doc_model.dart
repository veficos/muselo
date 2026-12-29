import 'package:flutter/widgets.dart' show IconData;

/// 说明文档的内容块（由 DocView 渲染）。各类段落文字里用反引号包住的片段按行内代码显示。
sealed class DocBlock {
  const DocBlock();
}

/// 正文段落。
class DocText extends DocBlock {
  final String text;
  const DocText(this.text);
}

/// 代码块。[language] 显示为语言标签，[title] 可选，显示在语言标签旁（例如文件名）。
class DocCode extends DocBlock {
  final String code;
  final String language;
  final String? title;
  const DocCode(this.code, {this.language = 'JavaScript', this.title});
}

/// 列表项；[level] 为缩进层级，从 0 开始。
class DocItem {
  final String text;
  final int level;
  const DocItem(this.text, [this.level = 0]);
}

/// 列表。每一项都形如 "`术语`：说明" 时按定义列表排成卡片。
class DocList extends DocBlock {
  final List<DocItem> items;
  const DocList(this.items);
}

/// 提示框的类型：普通信息或警告。
enum DocNoteKind { info, warning }

/// 提示框。
class DocNote extends DocBlock {
  final String text;
  final DocNoteKind kind;
  const DocNote(this.text, {this.kind = DocNoteKind.info});
}

/// 事件（或 API）说明卡片：名称、概述与细项。[prefix] 以弱化色显示在名称前。
class DocEvent extends DocBlock {
  final String name;
  final String summary;
  final List<DocItem> items;
  final String prefix;
  const DocEvent(this.name, this.summary, this.items, {this.prefix = 'EVENT_NAMES.'});
}

/// 文档中的一节；[id] 用于目录跳转。
class DocSection {
  final String id;
  final String title;

  /// 标题本身是 API 名称：按等宽字体显示，最后一个点之前的部分弱化。
  final bool code;
  final List<DocBlock> blocks;
  const DocSection(this.id, this.title, this.blocks, {this.code = false});
}

/// 一篇完整的说明文档。
class DocContent {
  final String title;

  /// 页首图标下的一句话说明（已本地化的文本）。
  final String subtitle;
  final IconData icon;

  /// 页首的关键约束标签，等宽显示。
  final List<String> chips;

  /// 引言；前 [introLead] 块显示在目录之前，其余显示在目录之后。
  final List<DocBlock> intro;
  final int introLead;
  final List<DocSection> sections;

  /// 定义项术语中要弱化显示的公共前缀，例如 `globalThis.muselo.`。
  final String? dimPrefix;

  /// 页脚说明，以及可选的原文链接文字与地址。
  final String? footer;
  final String? footerLinkLabel;
  final String? footerUrl;

  const DocContent({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.intro,
    required this.sections,
    this.chips = const [],
    this.introLead = 0,
    this.dimPrefix,
    this.footer,
    this.footerLinkLabel,
    this.footerUrl,
  });
}
