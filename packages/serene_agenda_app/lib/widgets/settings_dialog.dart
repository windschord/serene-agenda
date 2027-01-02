import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:serene_agenda_core/serene_agenda_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../platform/eventkit_channel.dart';
import '../platform/secure_secret_store.dart';
import '../state/serene_agenda_controller.dart';
import '../theme/serene_agenda_theme.dart';
import 'serene_brand_icon.dart';

/// Multi-tab Settings dialog: General, Calendar, AI, MCP Server, Security & Data.
class SettingsDialog extends StatefulWidget {
  final SereneAgendaController controller;

  const SettingsDialog({super.key, required this.controller});

  static Future<void> show(BuildContext context, SereneAgendaController controller) {
    return showDialog<void>(
      context: context,
      builder: (_) => SettingsDialog(controller: controller),
    );
  }

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> with SingleTickerProviderStateMixin {
  late TabController _tabs;
  final _icsNameCtrl = TextEditingController();
  final _icsUrlCtrl = TextEditingController();
  final _caldavUrlCtrl = TextEditingController();
  final _caldavUserCtrl = TextEditingController();
  final _caldavPassCtrl = TextEditingController();
  final _msClientIdCtrl = TextEditingController();
  final _apiKeyCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _baseUrlCtrl = TextEditingController();
  final _exportCtrl = TextEditingController();
  String _mcpToken = '';
  String? _aiTabFeedback;
  bool _aiTabFeedbackIsError = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 5, vsync: this);
    _msClientIdCtrl.text = widget.controller.repo.getSetting('ms_graph_client_id') ?? '';
    _loadProviderSecrets(widget.controller.aiProviderType);
    _loadMcpToken();
  }

  Future<void> _loadMcpToken() async {
    final token = await widget.controller.getOrCreateMcpToken();
    if (mounted) setState(() => _mcpToken = token);
  }

  Future<void> _loadProviderSecrets(AiProviderType type) async {
    final s = widget.controller.secretStore;
    final repo = widget.controller.repo;
    String key = '';
    String model = '';
    String baseUrl = '';
    switch (type) {
      case AiProviderType.claude:
        key = await s.read(SereneAgendaSecretKeys.claudeApiKey) ?? '';
        model = repo.getSetting('ai_claude_model') ?? 'claude-sonnet-4-20250514';
        break;
      case AiProviderType.openai:
        key = await s.read(SereneAgendaSecretKeys.openaiApiKey) ?? '';
        model = repo.getSetting('ai_openai_model') ?? 'gpt-4o-mini';
        baseUrl = repo.getSetting('ai_openai_base_url') ?? 'https://api.openai.com/v1';
        break;
      case AiProviderType.gemini:
        key = await s.read(SereneAgendaSecretKeys.geminiApiKey) ?? '';
        model = repo.getSetting('ai_gemini_model') ?? 'gemini-2.5-flash';
        break;
      case AiProviderType.ollama:
        model = repo.getSetting('ai_ollama_model') ?? 'llama3.2';
        baseUrl = repo.getSetting('ai_ollama_url') ?? 'http://127.0.0.1:11434';
        break;
      case AiProviderType.offlineHeuristic:
        break;
    }
    if (mounted) {
      setState(() {
        _apiKeyCtrl.text = key;
        _modelCtrl.text = model;
        _baseUrlCtrl.text = baseUrl;
      });
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    _icsNameCtrl.dispose();
    _icsUrlCtrl.dispose();
    _caldavUrlCtrl.dispose();
    _caldavUserCtrl.dispose();
    _caldavPassCtrl.dispose();
    _msClientIdCtrl.dispose();
    _apiKeyCtrl.dispose();
    _modelCtrl.dispose();
    _baseUrlCtrl.dispose();
    _exportCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: SizedBox(
        width: 680,
        height: 540,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 6),
              child: Row(
                children: [
                  // REQ-0036: 独自ブランドアイコン表示
                  const SereneBrandIcon(size: 22),
                  const SizedBox(width: 8),
                  const Text('設定', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            TabBar(
              controller: _tabs,
              isScrollable: true,
              tabs: const [
                Tab(text: '一般'),
                Tab(text: 'カレンダー同期'),
                Tab(text: 'AI設定'),
                Tab(text: 'ローカルMCP'),
                Tab(text: 'セキュリティ・データ'),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [
                  _buildGeneralTab(),
                  _buildCalendarTab(),
                  _buildAiTab(),
                  _buildMcpTab(),
                  _buildSecurityTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGeneralTab() {
    final c = widget.controller;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('外観テーマ', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        SegmentedButton<ThemeMode>(
          segments: const [
            ButtonSegment(value: ThemeMode.light, label: Text('ライト')),
            ButtonSegment(value: ThemeMode.dark, label: Text('ダーク')),
            ButtonSegment(value: ThemeMode.system, label: Text('システム連動')),
          ],
          selected: {c.themeMode},
          onSelectionChanged: (s) => c.setThemeMode(s.first),
        ),
        const SizedBox(height: 18),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Today ビューをプロジェクトごとにグループ表示'),
          value: c.groupTodayByProject,
          onChanged: (_) => c.toggleTodayGrouping(),
        ),
      ],
    );
  }

  Widget _buildCalendarTab() {
    final c = widget.controller;
    final sources = c.repo.listCalendarSources();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'macOS は Apple カレンダー (EventKit)、Windows は Outlook (Graph API) または ICS / CalDAV で同期できます。',
                style: TextStyle(fontSize: 12.5),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: c.syncingCalendars ? null : c.syncAllCalendars,
              icon: const Icon(Icons.sync, size: 16),
              label: Text(c.syncingCalendars ? '同期中...' : '今すぐ同期'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        // macOS EventKit
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: Theme.of(context).dividerColor),
          ),
          child: ListTile(
            leading: const Icon(Icons.apple),
            title: const Text('Apple カレンダー (EventKit)'),
            subtitle: Text(
              Platform.isMacOS ? 'macOS 標準カレンダーをローカルから直接取得' : 'macOS 専用機能',
            ),
            trailing: FilledButton.tonal(
              onPressed: Platform.isMacOS
                  ? () async {
                      const ek = EventKitCalendarProvider(sourceId: 'macos-eventkit');
                      final ok = await ek.requestAccess();
                      if (!ok) {
                        c.showStatus('カレンダーへのアクセスが許可されませんでした');
                        return;
                      }
                      await c.addCalendarSource(
                        const CalendarSource(
                          id: 'macos-eventkit',
                          provider: CalendarProviderType.eventkit,
                          displayName: 'Apple カレンダー',
                          enabled: true,
                        ),
                      );
                      await c.syncAllCalendars();
                    }
                  : null,
              child: const Text('連携'),
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Windows New Outlook (Microsoft Graph OAuth 2.0 PKCE)
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: Theme.of(context).dividerColor),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Microsoft Outlook / 新しい Outlook (Graph API + PKCE)', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                TextField(
                  controller: _msClientIdCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Entra ID アプリ クライアントID',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton.tonal(
                  onPressed: _connectMicrosoftGraph,
                  child: const Text('OAuth PKCE でサインイン'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // ICS Subscription URL
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: Theme.of(context).dividerColor),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('ICS 購読URL を追加（Google / Outlook / iCloud 公開URL）', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    SizedBox(
                      width: 150,
                      child: TextField(
                        controller: _icsNameCtrl,
                        decoration: const InputDecoration(labelText: '表示名', isDense: true, border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _icsUrlCtrl,
                        decoration: const InputDecoration(labelText: 'https://.../calendar.ics', isDense: true, border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: () async {
                        final url = _icsUrlCtrl.text.trim();
                        if (url.isEmpty) return;
                        final name = _icsNameCtrl.text.trim().isEmpty ? 'ICS カレンダー' : _icsNameCtrl.text.trim();
                        await c.addCalendarSource(
                          CalendarSource(
                            id: c.repo.newId(),
                            provider: CalendarProviderType.icsUrl,
                            displayName: name,
                            enabled: true,
                            configJson: jsonEncode({'url': url}),
                          ),
                        );
                        _icsNameCtrl.clear();
                        _icsUrlCtrl.clear();
                        setState(() {});
                      },
                      child: const Text('追加'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // CalDAV
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: Theme.of(context).dividerColor),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('CalDAV を追加（パスワードは OS キーチェーン保存）', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                TextField(
                  controller: _caldavUrlCtrl,
                  decoration: const InputDecoration(labelText: 'サーバーURL', isDense: true, border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _caldavUserCtrl,
                        decoration: const InputDecoration(labelText: 'ユーザー名', isDense: true, border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _caldavPassCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(labelText: 'パスワード', isDense: true, border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: () async {
                        final serverUrl = _caldavUrlCtrl.text.trim();
                        if (serverUrl.isEmpty) return;
                        final id = c.repo.newId();
                        await c.addCalendarSource(
                          CalendarSource(
                            id: id,
                            provider: CalendarProviderType.caldav,
                            displayName: 'CalDAV',
                            enabled: true,
                            configJson: jsonEncode({
                              'serverUrl': serverUrl,
                              'username': _caldavUserCtrl.text.trim(),
                            }),
                          ),
                          secretPassword: _caldavPassCtrl.text,
                        );
                        _caldavUrlCtrl.clear();
                        _caldavUserCtrl.clear();
                        _caldavPassCtrl.clear();
                        setState(() {});
                      },
                      child: const Text('追加'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        const Text('登録済みカレンダー', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        for (final s in sources)
          ListTile(
            dense: true,
            leading: Icon(s.enabled ? Icons.event_available : Icons.event_busy),
            title: Text('${s.displayName} (${s.provider.labelJa})'),
            subtitle: Text(s.lastError ?? (s.lastSyncedAt != null ? '最終同期: ${s.lastSyncedAt!.toLocal()}' : '未同期')),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline, size: 18),
              onPressed: () async {
                await c.removeCalendarSource(s.id);
                setState(() {});
              },
            ),
          ),
      ],
    );
  }

  Future<void> _connectMicrosoftGraph() async {
    final clientId = _msClientIdCtrl.text.trim();
    if (clientId.isEmpty) {
      widget.controller.showStatus('Entra ID クライアントIDを入力してください');
      return;
    }
    widget.controller.repo.setSetting('ms_graph_client_id', clientId);
    final verifier = MicrosoftGraphCalendarProvider.generatePkceVerifier();
    final challenge = MicrosoftGraphCalendarProvider.computeCodeChallenge(verifier);
    final state = generateRandomHexKey(byteLength: 16);
    try {
      final listener = await MicrosoftGraphCalendarProvider.startLoopbackListener(
        expectedState: state,
      );
      final authUri = MicrosoftGraphCalendarProvider.buildAuthorizeUri(
        clientId: clientId,
        redirectUri: listener.redirectUri,
        codeChallenge: challenge,
        state: state,
      );
      await launchUrl(authUri);
      final code = await listener.codeFuture;
      final tokens = await MicrosoftGraphCalendarProvider.exchangeCodeForTokens(
        clientId: clientId,
        code: code,
        redirectUri: listener.redirectUri,
        codeVerifier: verifier,
      );
      await widget.controller.secretStore.write(
        SereneAgendaSecretKeys.msGraphAccessToken,
        tokens.accessToken,
      );
      if (tokens.refreshToken != null) {
        await widget.controller.secretStore.write(
          SereneAgendaSecretKeys.msGraphRefreshToken,
          tokens.refreshToken!,
        );
      }
      widget.controller.repo.setSetting(
        'ms_graph_token_expires_at',
        tokens.expiresAt.toUtc().toIso8601String(),
      );
      await widget.controller.addCalendarSource(
        const CalendarSource(
          id: 'microsoft-graph',
          provider: CalendarProviderType.microsoftGraph,
          displayName: 'Microsoft Outlook',
          enabled: true,
        ),
      );
      await widget.controller.syncAllCalendars();
      if (mounted) setState(() {});
    } catch (e) {
      widget.controller.showStatus('Outlook連携エラー: $e');
    }
  }

  // REQ-0033: オフラインローカル解析の動作確認ボタンとダイアログ内インライン結果表示
  Widget _buildAiTab() {
    final c = widget.controller;
    final current = c.aiProviderType;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        DropdownButtonFormField<AiProviderType>(
          initialValue: current,
          decoration: const InputDecoration(
            labelText: 'AI プロバイダー',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: AiProviderType.values
              .map((t) => DropdownMenuItem(value: t, child: Text(t.labelJa)))
              .toList(),
          onChanged: (v) async {
            if (v == null) return;
            c.repo.setSetting('ai_provider', v.name);
            await _loadProviderSecrets(v);
            final msg = 'AIプロバイダーを ${v.labelJa} に変更しました';
            c.showStatus(msg);
            if (mounted) {
              setState(() {
                _aiTabFeedback = msg;
                _aiTabFeedbackIsError = false;
              });
            }
          },
        ),
        const SizedBox(height: 14),
        if (current == AiProviderType.offlineHeuristic) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: SereneAgendaColors.inboxBlue.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: SereneAgendaColors.inboxBlue.withValues(alpha: 0.25),
              ),
            ),
            child: const Text(
              'APIキー不要・外部通信ゼロで端末内の日時解析とGTDルールを用いて提案を生成します。',
              style: TextStyle(fontSize: 12.5),
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () async {
                try {
                  final msg = await c.runLocalHeuristicDiagnostic();
                  if (mounted) {
                    setState(() {
                      _aiTabFeedback = msg;
                      _aiTabFeedbackIsError = false;
                    });
                  }
                } catch (e) {
                  final msg = 'ローカル解析の確認に失敗しました: $e';
                  c.showStatus(msg);
                  if (mounted) {
                    setState(() {
                      _aiTabFeedback = msg;
                      _aiTabFeedbackIsError = true;
                    });
                  }
                }
              },
              icon: const Icon(Icons.play_arrow_outlined, size: 18),
              label: const Text('ローカル解析の動作確認'),
            ),
          ),
        ],
        if (current != AiProviderType.offlineHeuristic && current != AiProviderType.ollama)
          TextField(
            controller: _apiKeyCtrl,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'APIキー（OSキーチェーンに暗号化保存）',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        if (current == AiProviderType.openai || current == AiProviderType.ollama) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _baseUrlCtrl,
            decoration: const InputDecoration(
              labelText: 'ベースURL',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
        if (current != AiProviderType.offlineHeuristic) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _modelCtrl,
            decoration: const InputDecoration(
              labelText: 'モデル名',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton(
                onPressed: () async {
                  final s = c.secretStore;
                  final repo = c.repo;
                  switch (c.aiProviderType) {
                    case AiProviderType.claude:
                      await s.write(SereneAgendaSecretKeys.claudeApiKey, _apiKeyCtrl.text.trim());
                      repo.setSetting('ai_claude_model', _modelCtrl.text.trim());
                      break;
                    case AiProviderType.openai:
                      await s.write(SereneAgendaSecretKeys.openaiApiKey, _apiKeyCtrl.text.trim());
                      repo.setSetting('ai_openai_model', _modelCtrl.text.trim());
                      repo.setSetting('ai_openai_base_url', _baseUrlCtrl.text.trim());
                      break;
                    case AiProviderType.gemini:
                      await s.write(SereneAgendaSecretKeys.geminiApiKey, _apiKeyCtrl.text.trim());
                      repo.setSetting('ai_gemini_model', _modelCtrl.text.trim());
                      break;
                    case AiProviderType.ollama:
                      repo.setSetting('ai_ollama_url', _baseUrlCtrl.text.trim());
                      repo.setSetting('ai_ollama_model', _modelCtrl.text.trim());
                      break;
                    case AiProviderType.offlineHeuristic:
                      break;
                  }
                  const msg = 'AI設定を保存しました';
                  c.showStatus(msg);
                  if (mounted) {
                    setState(() {
                      _aiTabFeedback = msg;
                      _aiTabFeedbackIsError = false;
                    });
                  }
                },
                child: const Text('保存'),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: () async {
                  try {
                    final provider = await c.buildActiveLlmProvider();
                    final ok = await provider.testConnection();
                    final msg = ok ? '接続テストに成功しました' : '接続テストに失敗しました';
                    c.showStatus(msg);
                    if (mounted) {
                      setState(() {
                        _aiTabFeedback = msg;
                        _aiTabFeedbackIsError = !ok;
                      });
                    }
                  } catch (e) {
                    final msg = '接続テストに失敗しました: $e';
                    c.showStatus(msg);
                    if (mounted) {
                      setState(() {
                        _aiTabFeedback = msg;
                        _aiTabFeedbackIsError = true;
                      });
                    }
                  }
                },
                child: const Text('接続テスト'),
              ),
            ],
          ),
        ],
        if (_aiTabFeedback != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: (_aiTabFeedbackIsError
                      ? SereneAgendaColors.deadlineRed
                      : SereneAgendaColors.logbookGreen)
                  .withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: (_aiTabFeedbackIsError
                        ? SereneAgendaColors.deadlineRed
                        : SereneAgendaColors.logbookGreen)
                    .withValues(alpha: 0.3),
              ),
            ),
            child: Text(
              _aiTabFeedback!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _aiTabFeedbackIsError
                    ? SereneAgendaColors.deadlineRed
                    : SereneAgendaColors.logbookGreen,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMcpTab() {
    final c = widget.controller;
    final stdioConfig = const JsonEncoder.withIndent('  ').convert({
      'mcpServers': {
        'serene-agenda': {
          'command': '/path/to/serene-agenda-mcp',
          'args': ['--db', c.database.filePath ?? '/path/to/serene_agenda.db'],
        },
      },
    });

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('ローカル HTTP MCP サーバーを有効化'),
          subtitle: const Text('127.0.0.1 のみにバインド・Bearerトークン必須・既定OFF'),
          value: c.isMcpHttpRunning,
          onChanged: (v) async {
            await c.toggleMcpHttpServer(v);
            if (mounted) setState(() {});
          },
        ),
        if (c.isMcpHttpRunning) ...[
          SelectableText('URL: http://127.0.0.1:${c.mcpHttpPort}/mcp'),
          const SizedBox(height: 4),
        ],
        Row(
          children: [
            Expanded(
              child: SelectableText(
                'Bearer Token: $_mcpToken',
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.copy, size: 16),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: _mcpToken));
                c.showStatus('トークンをコピーしました');
              },
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Text('Claude Desktop 用 stdio 設定例', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
          ),
          child: SelectableText(
            stdioConfig,
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
          ),
        ),
      ],
    );
  }

  Widget _buildSecurityTab() {
    final c = widget.controller;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            c.isDatabaseEncrypted ? Icons.verified_user : Icons.shield_outlined,
            color: c.isDatabaseEncrypted ? SereneAgendaColors.logbookGreen : SereneAgendaColors.somedayTan,
          ),
          title: Text(
            c.isDatabaseEncrypted
                ? 'SQLCipher AES-256 暗号化が有効です'
                : 'SQLite ローカルモード（開発環境 / SQLCipher未ロード）',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: const Text('Node.js / npm / WebView 完全ゼロ構成。APIキー・DB鍵はOSキーチェーンにのみ保存。'),
        ),
        const Divider(height: 20),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              icon: const Icon(Icons.download, size: 16),
              label: const Text('JSON バックアップ生成'),
              onPressed: () => setState(() => _exportCtrl.text = c.exportJsonBackup()),
            ),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.description_outlined, size: 16),
              label: const Text('Markdown エクスポート'),
              onPressed: () => setState(() => _exportCtrl.text = c.exportMarkdownBackup()),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.upload, size: 16),
              label: const Text('JSON を復元'),
              onPressed: () {
                if (_exportCtrl.text.trim().isEmpty) return;
                c.importJsonBackup(_exportCtrl.text);
              },
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _exportCtrl,
          minLines: 8,
          maxLines: 14,
          style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace'),
          decoration: const InputDecoration(
            hintText: 'エクスポート結果がここに表示されます（復元したいJSONを貼り付けることも可能です）',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}
