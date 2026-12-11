# Emacs Slack MCP

Slack 公式 MCP サーバーへの接続を試す Emacs Lisp パッケージです。開発の範囲は [開発計画](docs/plan.md) を参照してください。

## 接続試験

Emacs 29.1 以降と `openssl` を使用します。試験用ワークスペースで [manifest.json](manifest.json) から Slack アプリを作成し、アプリ設定の **Agents** で Slack MCP Server を有効にしてください。

1. `M-x load-file` で [lisp/emacs-slack-mcp.el](lisp/emacs-slack-mcp.el) を読み込みます。
2. `M-x mcp-slack-set-client-id` を実行し、Slack アプリの **Basic Information → App Credentials → Client ID** の値を入力します。設定は Emacs の Customize に保存されます。
3. `M-x mcp-slack-login` を実行し、ブラウザで認可します。コールバックはマニフェストと同じ `http://localhost:8765/slack/oauth/callback` を使います。
4. Emacs のミニバッファーに認証完了が表示されたら、`M-x mcp-slack-connect` と `M-x mcp-slack-list-tools` を順に実行します。
5. 一覧に表示された入力スキーマを参照し、`M-x mcp-slack-call-tool` で `slack_read_channel` を呼び出します。履歴取得を確認したら、同じコマンドで `slack_send_message` を選び、試験用の公開チャンネルへ投稿します。引数は JSON オブジェクトで入力します。

現在のプロトタイプは認証トークンを実行中の Emacs のメモリに保持します。ツールの応答は `*Slack MCP*` バッファーに表示します。

アプリの設定に入力する値は Client ID のみです。OAuth には PKCE を使い、取得したユーザーアクセストークンで MCP サーバーに接続します。
