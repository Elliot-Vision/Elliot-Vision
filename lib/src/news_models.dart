enum NewsLevel { review, watch, quiet }

extension NewsLevelLabel on NewsLevel {
  String get label => switch (this) {
        NewsLevel.review => 'Genauer prüfen',
        NewsLevel.watch => 'Weiter beobachten',
        NewsLevel.quiet => 'Aktuell keine wesentlichen Neuigkeiten',
      };
}

class NewsCandidate {
  const NewsCandidate({
    required this.title,
    required this.publisher,
    required this.url,
    required this.publishedAt,
    required this.tickerMatched,
    required this.verifiedPublisher,
  });

  final String title;
  final String publisher;
  final Uri url;
  final DateTime publishedAt;
  final bool tickerMatched;
  final bool verifiedPublisher;
}

class NewsItem extends NewsCandidate {
  NewsItem(
    NewsCandidate source, {
    required this.level,
    required this.reason,
    required this.topic,
    required this.uncertain,
  }) : super(
          title: source.title,
          publisher: source.publisher,
          url: source.url,
          publishedAt: source.publishedAt,
          tickerMatched: source.tickerMatched,
          verifiedPublisher: source.verifiedPublisher,
        );
  final NewsLevel level;
  final String reason;
  final String topic;
  final bool uncertain;
}
