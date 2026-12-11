# Emacs Slack MCP

Slack 公式 MCP サーバーへの接続を試す Emacs Lisp パッケージです。0.1.0 では `M-x` から OAuth 認証、ツール一覧、メッセージの履歴取得と投稿を試せます。チャンネル一覧やスレッドを表示する画面は [UI 計画](docs/ui-plan.md) を参照してください。

## 導入

Emacs 29.1 以降、Emacs から実行できる `openssl`、Slack の内部利用アプリを登録できるワークスペースが必要です。

1. [GitHub の v0.1.0 リリース](https://github.com/chiilabo/emacs-slack-mcp/releases/tag/v0.1.0) の **Source code (zip)** をダウンロードして展開します。Git を使う場合は、以下のコマンドで同じ版を取得できます。

   ```sh
   git clone --branch v0.1.0 https://github.com/chiilabo/emacs-slack-mcp.git
   ```

2. [Slack のアプリ設定](https://api.slack.com/apps) で **Create New App → Paste a manifest** を選び、[manifest.json](manifest.json) の内容を JSON として貼り付けます。ワークスペースを選んでアプリを作成し、**Agents** で **Slack Model Context Protocol (MCP) Server** をオンにします。 [Slack 公式の設定手順](https://docs.slack.dev/ai/slack-mcp-server/developing/)
3. Emacs の `M-x load-file` で、展開先の [lisp/emacs-slack-mcp.el](lisp/emacs-slack-mcp.el) を読み込みます。
4. `M-x mcp-slack-set-client-id` で、Slack アプリの **Basic Information → App Credentials → Client ID** の値を入力します。Client ID は Emacs の Customize に保存されます。

## 接続試験

1. `M-x mcp-slack-login` を実行し、ブラウザで認可します。コールバックには `http://localhost:8765/slack/oauth/callback` を使用します。
2. Emacs のミニバッファーに認証完了が表示されたら、`M-x mcp-slack-connect`、`M-x mcp-slack-list-tools` の順に実行します。
3. `M-x mcp-slack-call-tool` で `slack_read_channel` を選び、引数に `{"channel_id":"C_TEST_CHANNEL_ID","limit":3}` を入力します。チャンネル ID は試験用の公開チャンネルのものに置き換えてください。
4. 投稿を試す場合は、同じコマンドで `slack_send_message` を選び、`{"channel_id":"C_TEST_CHANNEL_ID","message":"接続テスト"}` を入力します。この操作は Slack に直接投稿します。

認証トークンは実行中の Emacs のメモリに保持します。Emacs を再起動したらログインからやり直してください。ツールの応答は `*Slack MCP*` バッファーに表示します。

アプリの設定に入力する値は Client ID のみです。OAuth には PKCE を使い、取得したユーザーアクセストークンで MCP サーバーに接続します。
