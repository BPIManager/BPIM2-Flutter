import 'dart:convert';

/// scraper.js から届くメッセージ
sealed class ScraperMessage {
  const ScraperMessage();

  factory ScraperMessage.parse(String raw) {
    final msg = jsonDecode(raw) as Map<String, dynamic>;
    return switch (msg['type']) {
      'progress' => ScraperProgress(
        level: msg['level'] as String,
        page: msg['page'] as int,
        songs: msg['songs'] as int,
      ),
      'done' => ScraperDone(
        csv: msg['csv'] as String,
        songs: msg['songs'] as int,
      ),
      _ => ScraperError('${msg['message']}'),
    };
  }
}

class ScraperProgress extends ScraperMessage {
  const ScraperProgress({
    required this.level,
    required this.page,
    required this.songs,
  });

  final String level;
  final int page;
  final int songs;
}

class ScraperDone extends ScraperMessage {
  const ScraperDone({required this.csv, required this.songs});

  final String csv;
  final int songs;
}

class ScraperError extends ScraperMessage {
  const ScraperError(this.message);

  final String message;
}
