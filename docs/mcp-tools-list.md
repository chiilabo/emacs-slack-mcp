# Slack MCP ツール一覧の取得結果

2026-12-11、接続プロトタイプの `emacs-slack-mcp-list-tools` を実行し、実環境の Slack MCP サーバーから以下の5件を取得した。公開用の記録として、ツール名と入力スキーマを残し、応答の説明文に含まれていたユーザー識別子は省略した。

| ツール | 用途 | 必須引数 |
| --- | --- | --- |
| `slack_send_message` | メッセージを送信する | `channel_id`, `message` |
| `slack_schedule_message` | メッセージの送信を予約する | `channel_id`, `message`, `post_at` |
| `slack_read_channel` | チャンネルの履歴を新しい順に取得する | `channel_id` |
| `slack_read_thread` | 親メッセージとスレッドの返信を取得する | `channel_id`, `message_ts` |
| `slack_send_message_draft` | Slack の下書きを作成する | `channel_id`, `message` |

## 入力スキーマ

各ツールは JSON オブジェクトを受け取る。表の必須引数のうち `post_at` は整数の UNIX タイムスタンプで、残りは文字列。

| ツール | 任意引数 |
| --- | --- |
| `slack_send_message` | `thread_ts` (文字列), `reply_broadcast` (真偽値), `draft_id` (文字列), `unfurl_app_links` (真偽値) |
| `slack_schedule_message` | `thread_ts` (文字列), `reply_broadcast` (真偽値) |
| `slack_read_channel` | `limit` (整数、1〜100), `cursor`, `latest`, `oldest`, `response_format` (いずれも文字列) |
| `slack_read_thread` | `limit` (整数、1〜1000), `cursor`, `latest`, `oldest`, `response_format` (いずれも文字列) |
| `slack_send_message_draft` | `thread_ts` (文字列) |

`slack_read_channel` と `slack_read_thread` は `readOnlyHint` と `idempotentHint` がともに真だった。ほかの3件では両方が偽だった。

この時点で確認できたのは一覧の取得と各ツールの入力スキーマまで。試験用チャンネルでの履歴取得と投稿は未確認。
