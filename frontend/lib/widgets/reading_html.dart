import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

class ReadingHtml extends StatelessWidget {
  const ReadingHtml({super.key, required this.html});

  final String html;

  static const _textColor = Color(0xFF334155);

  @override
  Widget build(BuildContext context) {
    final fragment = html_parser.parseFragment(html);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _buildNodes(fragment.nodes),
    );
  }

  List<Widget> _buildNodes(List<dom.Node> nodes) {
    final widgets = <Widget>[];
    for (final node in nodes) {
      if (node is dom.Text) {
        final text = node.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (text.isNotEmpty) {
          widgets.add(
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(text, style: const TextStyle(color: _textColor)),
            ),
          );
        }
        continue;
      }
      if (node is! dom.Element) continue;

      switch (node.localName) {
        case 'br':
          widgets.add(const SizedBox(height: 8));
          break;
        case 'img':
          widgets.add(_buildImage(node));
          break;
        case 'table':
          widgets.add(_buildTable(node));
          break;
        case 'ul':
        case 'ol':
          widgets.add(_buildList(node));
          break;
        case 'p':
        case 'h1':
        case 'h2':
        case 'h3':
        case 'h4':
          widgets.add(_buildParagraph(node));
          break;
        case 'div':
          if (node.children.any(_isBlockElement)) {
            widgets.addAll(_buildNodes(node.nodes));
          } else {
            widgets.add(_buildParagraph(node));
          }
          break;
        default:
          if (node.children.any(_isBlockElement)) {
            widgets.addAll(_buildNodes(node.nodes));
          } else {
            widgets.add(_buildParagraph(node));
          }
          break;
      }
    }
    return widgets;
  }

  bool _isBlockElement(dom.Element element) => const {
    'p',
    'div',
    'table',
    'ul',
    'ol',
    'h1',
    'h2',
    'h3',
    'h4',
  }.contains(element.localName);

  Widget _buildParagraph(dom.Element element) {
    final isHeading = element.localName?.startsWith('h') ?? false;
    return Padding(
      padding: EdgeInsets.only(
        bottom: isHeading ? 10 : 8,
        top: isHeading ? 4 : 0,
      ),
      child: Text.rich(
        _inlineSpan(element),
        style: TextStyle(
          color: _textColor,
          fontSize: isHeading ? 16 : 14,
          height: 1.55,
          fontWeight: isHeading ? FontWeight.w700 : FontWeight.normal,
        ),
      ),
    );
  }

  Widget _buildTable(dom.Element element) {
    final rows = element.querySelectorAll('tr');
    final tableRows = <TableRow>[];
    for (final row in rows) {
      final cells = row.children
          .where((cell) => cell.localName == 'td' || cell.localName == 'th')
          .toList();
      if (cells.isEmpty) continue;
      tableRows.add(
        TableRow(
          decoration: BoxDecoration(
            color: cells.any((cell) => cell.localName == 'th')
                ? const Color(0xFFF1F5F9)
                : Colors.white,
          ),
          children: cells
              .map(
                (cell) => Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text.rich(
                    _inlineSpan(cell),
                    style: const TextStyle(
                      color: _textColor,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ),
              )
              .toList(growable: false),
        ),
      );
    }
    if (tableRows.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFE2E8F0)),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Table(
        defaultColumnWidth: const FlexColumnWidth(),
        border: TableBorder.all(color: const Color(0xFFE2E8F0), width: 0.7),
        children: tableRows,
      ),
    );
  }

  Widget _buildList(dom.Element element) {
    final items = element.children.where((child) => child.localName == 'li');
    var index = 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: items
            .map((item) {
              index++;
              final marker = element.localName == 'ol' ? '$index.' : '•';
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text(
                        marker,
                        style: const TextStyle(color: _textColor),
                      ),
                    ),
                    Expanded(
                      child: Text.rich(
                        _inlineSpan(item),
                        style: const TextStyle(color: _textColor, height: 1.5),
                      ),
                    ),
                  ],
                ),
              );
            })
            .toList(growable: false),
      ),
    );
  }

  InlineSpan _inlineSpan(dom.Node node, {TextStyle? parentStyle}) {
    if (node is dom.Text) {
      return TextSpan(text: node.text, style: parentStyle);
    }
    if (node is! dom.Element) return const TextSpan();

    final classes = node.classes;
    if (classes.contains('blank')) {
      final number = node.attributes['data-q'] ?? '?';
      return TextSpan(
        text: '[ $number ]',
        style: const TextStyle(
          color: Color(0xFF0F766E),
          fontWeight: FontWeight.w700,
          decoration: TextDecoration.underline,
          decorationStyle: TextDecorationStyle.dotted,
        ),
      );
    }
    if (node.localName == 'img') {
      return WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: _buildImage(node, inline: true),
      );
    }

    final style = switch (node.localName) {
      'b' || 'strong' => (parentStyle ?? const TextStyle()).merge(
        const TextStyle(fontWeight: FontWeight.w700),
      ),
      'i' || 'em' => (parentStyle ?? const TextStyle()).merge(
        const TextStyle(fontStyle: FontStyle.italic),
      ),
      'u' => (parentStyle ?? const TextStyle()).merge(
        const TextStyle(decoration: TextDecoration.underline),
      ),
      _ => parentStyle,
    };
    return TextSpan(
      style: style,
      children: node.nodes
          .map((child) => _inlineSpan(child, parentStyle: style))
          .toList(growable: false),
    );
  }

  Widget _buildImage(dom.Element element, {bool inline = false}) {
    final source = element.attributes['src'] ?? '';
    final image = _imageFromSource(source);
    final constrained = ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: inline ? 180 : 300,
        maxHeight: inline ? 80 : 220,
      ),
      child: image,
    );
    if (inline) return constrained;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Align(alignment: Alignment.centerLeft, child: constrained),
    );
  }

  Widget _imageFromSource(String source) {
    final dataUri = RegExp(
      r'^data:image/[a-zA-Z0-9.+-]+;base64,(.+)$',
      dotAll: true,
    ).firstMatch(source);
    if (dataUri != null) {
      try {
        return Image.memory(
          base64Decode(dataUri.group(1)!),
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => _imagePlaceholder('Ảnh không hợp lệ'),
        );
      } on FormatException {
        return _imagePlaceholder('Ảnh không hợp lệ');
      }
    }
    return _imagePlaceholder('Ảnh không được hỗ trợ');
  }

  Widget _imagePlaceholder(String message) => Container(
    constraints: const BoxConstraints(minWidth: 100, minHeight: 48),
    alignment: Alignment.center,
    color: const Color(0xFFF1F5F9),
    padding: const EdgeInsets.all(8),
    child: Text(
      message,
      style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
    ),
  );
}
