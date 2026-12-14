import 'package:agy_go/ui/chat/markdown_split.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MarkdownBlockSplit', () {
    test('keeps fenced code blocks and agy-card fences unbroken across blank lines', () {
      const md = '''First long paragraph that explains the architectural change in detail so it exceeds minimum block chunk thresholds cleanly.

```dart
void hello() {

  print('still inside fence');
}
```

```agy-card
{"kind": "status", "title": "Build",

 "detail": "Passing"}
```

Trailing streaming paragraph still being typed''';

      final res = MarkdownBlockSplit.split(md, streaming: true);
      expect(res.settled, hasLength(3));
      expect(res.settled[1], contains("print('still inside fence');"));
      expect(res.settled[2], contains('"detail": "Passing"'));
      expect(res.tail, 'Trailing streaming paragraph still being typed');
    });

    test('keeps ordered lists and display math blocks intact across internal blank lines', () {
      const md = '''Introductory section describing what follows with enough characters to form its own independent cached block cleanly.

1. First list item with detail.

2. Second list item continuing numbering without reset.

\$\$
a = b + c

d = e + f
\$\$

Final conclusion block.''';

      final res = MarkdownBlockSplit.split(md, streaming: false);
      expect(res.settled.any((b) => b.contains('1. First') && b.contains('2. Second')), isTrue);
      expect(res.settled.any((b) => b.contains('a = b + c') && b.contains('d = e + f')), isTrue);
      expect(res.tail, 'Final conclusion block.');
    });

    test('falls back to single unsplit tail when reference links or footnotes appear', () {
      const md = '''First paragraph referencing [docs].

Second paragraph with plenty of characters to qualify normally for splitting.

[docs]: https://example.com''';

      final res = MarkdownBlockSplit.split(md, streaming: false);
      expect(res.settled, isEmpty);
      expect(res.tail, md);
    });
  });
}
