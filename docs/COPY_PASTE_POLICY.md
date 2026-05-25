# Copy And Paste Policy

本文档记录 `swift-markdown-engine` 对普通文本复制、剪切与粘贴的约束。

## Text Fidelity

普通文本复制粘贴必须保留用户选中的真实文本内容。选区开头或结尾的空格、制表符、换行等不可见字符也是内容的一部分，不应被自动忽略、裁剪或折叠。

示例：

```text
 ABCD
```

粘贴后必须仍然包含开头空格。

```text

ABCD
```

粘贴后必须仍然包含开头换行。

## Platform Behavior

- AppKit `NativeTextView` 的普通文本粘贴通过 `MarkdownPasteRules.sanitizedText(_:)` 处理。
- UIKit `NativeUITextView` 的普通文本粘贴也通过 `MarkdownPasteRules.sanitizedText(_:)` 处理。
- `EditorSession.pasteText` 使用同一条 Core 规则，确保模型层和平台层一致。
- 当前普通文本 sanitizer 是保真规则：输入什么文本，就返回什么文本。

## Exceptions

图片或文件粘贴生成 block embed 时，可以为了保持 Markdown block 边界在插入内容前后补换行。这是结构化 embed 插入规则，不适用于普通文本粘贴。

WYSIWYG 模式下，隐藏 Markdown marker 是否出现在复制内容中取决于 display projection：如果 marker 没有进入 editable text storage，就不会被复制；如果字符真实存在于 editable text storage 中，则复制粘贴规则不应额外裁剪它。
