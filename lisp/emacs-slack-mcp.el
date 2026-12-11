;;; emacs-slack-mcp.el --- Slack MCP connection prototype -*- lexical-binding: t; -*-

;; Version: 0.1.0
;; Package-Requires: ((emacs "29.1"))

;;; Commentary:
;; Authorize a Slack internal app and try its MCP tools from Emacs.

;;; Code:

(require 'browse-url)
(require 'cl-lib)
(require 'cus-edit)
(require 'json)
(require 'subr-x)
(require 'url)
(require 'url-http)
(require 'url-parse)
(require 'url-util)

(defvar-local url-http-response-status nil)
(defvar-local url-http-end-of-headers nil)

(defgroup emacs-slack-mcp nil
  "Slack MCP connection prototype."
  :group 'applications)

(defcustom emacs-slack-mcp-client-id ""
  "Client ID of the internal Slack app."
  :type 'string)

;;;###autoload
(defun mcp-slack-set-client-id (client-id)
  "Set and save the Slack app CLIENT-ID using Emacs Customize."
  (interactive (list (read-string "Slack app Client ID: "
                                  emacs-slack-mcp-client-id)))
  (let ((value (string-trim client-id)))
    (when (string-empty-p value)
      (user-error "Enter the Slack app Client ID"))
    (customize-save-variable 'emacs-slack-mcp-client-id value)
    (when (custom-file t)
      (message "Slack app Client ID saved"))))

(defconst emacs-slack-mcp--callback-path "/slack/oauth/callback")
(defconst emacs-slack-mcp--port 8765)
(defconst emacs-slack-mcp--redirect
  (format "http://localhost:%d%s" emacs-slack-mcp--port
          emacs-slack-mcp--callback-path))
(defconst emacs-slack-mcp--endpoint "https://mcp.slack.com/mcp")

(defvar emacs-slack-mcp--token nil)
(defvar emacs-slack-mcp--session nil)
(defvar emacs-slack-mcp--protocol nil)
(defvar emacs-slack-mcp--request-id 0)
(defvar emacs-slack-mcp--listener nil)

(defun mcp-slack--random ()
  (unless (executable-find "openssl")
    (user-error "OpenSSL is required to generate OAuth random values"))
  (with-temp-buffer
    (unless (eq 0 (call-process "openssl" nil '(t nil) nil "rand" "-hex" "32"))
      (error "Could not generate OAuth random values"))
    (string-trim (buffer-string))))

(defun mcp-slack--post (url headers data)
  (let* ((url-request-method "POST")
         (url-request-extra-headers headers)
         (url-request-data data)
         (url-max-redirections 0)
         (url-debug nil)
         (buffer (url-retrieve-synchronously url t t 20)))
    (unless buffer (error "Slack HTTP request timed out"))
    (unwind-protect
        (with-current-buffer buffer
          (unless (and (integerp url-http-response-status)
                       (<= 200 url-http-response-status 299))
            (error "Slack HTTP request failed (status %s)" url-http-response-status))
          (save-restriction
            (widen)
            (let* ((body-start url-http-end-of-headers)
                   (headers
                    (save-restriction
                      (narrow-to-region (point-min) body-start)
                      (list (mail-fetch-field "Mcp-Session-Id")
                            (mail-fetch-field "Content-Type")))))
              (goto-char body-start)
              (skip-chars-forward "\r\n")
              (append headers
                      (list (decode-coding-string
                             (buffer-substring-no-properties (point) (point-max))
                             'utf-8))))))
      (kill-buffer buffer))))

(defun mcp-slack--exchange (client-id verifier code)
  (condition-case err
      (let* ((response
              (mcp-slack--post
               "https://slack.com/api/oauth.v2.user.access"
               '(("Content-Type" . "application/x-www-form-urlencoded"))
               (url-build-query-string
                `(("client_id" ,client-id)
                  ("grant_type" "authorization_code")
                  ("redirect_uri" ,emacs-slack-mcp--redirect)
                  ("code_verifier" ,verifier)
                  ("code" ,code)))))
             (result (json-parse-string (nth 2 response) :object-type 'alist))
             (token (alist-get 'access_token result)))
        (unless (and (eq t (alist-get 'ok result)) (stringp token))
          (error "OAuth exchange failed (%s)" (or (alist-get 'error result)
                                                  "missing user token")))
        (setq emacs-slack-mcp--token token
              emacs-slack-mcp--protocol nil
              emacs-slack-mcp--session nil)
        (message "Slack OAuth complete. Run M-x mcp-slack-connect."))
    (error (message "Slack OAuth failed: %s" (error-message-string err)))))

(defun mcp-slack--callback (process chunk)
  (let ((request (concat (process-get process 'request) chunk)))
    (cond
     ((> (length request) 8192) (delete-process process))
     ((not (string-match-p "\r\n\r\n" request))
      (process-put process 'request request))
     (t
      (let* ((listener (process-get process 'listener))
             (query
              (when (string-match
                     (concat "\\`GET " (regexp-quote emacs-slack-mcp--callback-path)
                             "\\?\\([^ ]+\\) HTTP/1\\.[01]\r\n")
                     request)
                (url-parse-query-string (match-string 1 request))))
             (valid (and (process-live-p listener)
                         (equal (cadr (assoc "state" query))
                                (process-get listener 'state))))
             (code (and valid (cadr (assoc "code" query))))
             (status (if valid "200 OK" "400 Bad Request"))
             (body (if code "Callback received. Return to Emacs."
                     "Slack authorization was not completed.")))
        (process-send-string
         process (format "HTTP/1.1 %s\r\nContent-Type: text/plain\r\nCache-Control: no-store\r\nConnection: close\r\nContent-Length: %d\r\n\r\n%s"
                         status (string-bytes body) body))
        (delete-process process)
        (when valid
          (delete-process listener)
          (if code
              (run-at-time 0 nil #'mcp-slack--exchange
                           (process-get listener 'client-id)
                           (process-get listener 'verifier) code)
            (message "Slack authorization was declined or returned no code."))))))))

;;;###autoload
(defun mcp-slack-login ()
  "Authorize the configured Slack app in the browser."
  (interactive)
  (when (string-empty-p emacs-slack-mcp-client-id)
    (user-error "Run M-x mcp-slack-set-client-id first"))
  (let* ((verifier (mcp-slack--random))
         (state (mcp-slack--random))
         (challenge (base64url-encode-string
                     (secure-hash 'sha256 verifier nil nil t) t))
         (client-id emacs-slack-mcp-client-id)
         (query (url-build-query-string
                 `(("client_id" ,client-id)
                   ("scope" "channels:history,chat:write")
                   ("response_type" "code")
                   ("redirect_uri" ,emacs-slack-mcp--redirect)
                   ("code_challenge" ,challenge)
                   ("code_challenge_method" "S256")
                   ("state" ,state)))))
    (when (process-live-p emacs-slack-mcp--listener)
      (delete-process emacs-slack-mcp--listener))
    (setq emacs-slack-mcp--listener
          (make-network-process
           :name "Slack OAuth" :server t :family 'ipv4 :host "127.0.0.1"
           :service emacs-slack-mcp--port :noquery t
           :plist (list 'state state 'verifier verifier 'client-id client-id)
           :filter #'mcp-slack--callback
           :log (lambda (server client _message)
                  (process-put client 'listener server)
                  (run-at-time 10 nil
                               (lambda ()
                                 (when (process-live-p client)
                                   (delete-process client)))))))
    (run-at-time 180 nil
                 (lambda (listener)
                   (when (process-live-p listener)
                     (delete-process listener)
                     (message "Slack authorization timed out.")))
                 emacs-slack-mcp--listener)
    (browse-url (concat "https://slack.com/oauth/v2_user/authorize?" query))))

(defun mcp-slack--response (content-type body id)
  (if (and content-type (string-prefix-p "text/event-stream" content-type))
      (catch 'reply
        (dolist (event (split-string body "\r?\n\r?\n" t))
          (let (data)
            (dolist (line (split-string event "\r?\n"))
              (when (string-prefix-p "data:" line)
                (push (string-remove-prefix " " (substring line 5)) data)))
            (when data
              (let ((message (json-parse-string
                              (string-join (nreverse data) "\n") :object-type 'alist)))
                (when (equal id (alist-get 'id message))
                  (throw 'reply message)))))))
    (json-parse-string body :object-type 'alist)))

(defun mcp-slack--json-request (payload)
  "Serialize PAYLOAD as ASCII JSON for the Emacs HTTP request builder."
  ;; URL can combine UTF-8 bytes with a multibyte header string.
  (replace-regexp-in-string
   "[^[:ascii:]]"
   (lambda (match)
     (let ((codepoint (aref match 0)))
       (if (< codepoint #x10000)
           (format "\\u%04x" codepoint)
         (let ((offset (- codepoint #x10000)))
           (format "\\u%04x\\u%04x" (+ #xd800 (ash offset -10))
                   (+ #xdc00 (logand offset #x3ff)))))))
   (let ((json (json-serialize payload)))
     (if (multibyte-string-p json) json (decode-coding-string json 'utf-8)))
   t t))

(defun mcp-slack--rpc (method &optional params notification)
  (unless emacs-slack-mcp--token (user-error "Run M-x mcp-slack-login first"))
  (let* ((id (unless notification (cl-incf emacs-slack-mcp--request-id)))
         (payload (append `((jsonrpc . "2.0") (method . ,method))
                          (when id `((id . ,id)))
                          (when params `((params . ,params)))))
         (headers (append
                   `(("Authorization" . ,(concat "Bearer " emacs-slack-mcp--token))
                     ("Content-Type" . "application/json")
                     ("Accept" . "application/json, text/event-stream"))
                   (when emacs-slack-mcp--session
                     `(("Mcp-Session-Id" . ,emacs-slack-mcp--session)))
                   (when emacs-slack-mcp--protocol
                     `(("MCP-Protocol-Version" . ,emacs-slack-mcp--protocol)))))
         (response (mcp-slack--post emacs-slack-mcp--endpoint headers
                                         (mcp-slack--json-request payload))))
    (unless notification
      (let ((reply (mcp-slack--response (nth 1 response) (nth 2 response) id)))
        (unless (and reply (equal id (alist-get 'id reply)))
          (error "Slack MCP returned no matching response for %s" method))
        (when-let ((failure (alist-get 'error reply)))
          (error "Slack MCP %s failed (code %s)" method (alist-get 'code failure)))
        (when (equal method "initialize")
          (setq emacs-slack-mcp--session (car response)))
        (alist-get 'result reply)))))

;;;###autoload
(defun mcp-slack-connect ()
  "Initialize a Slack MCP session."
  (interactive)
  (setq emacs-slack-mcp--session nil emacs-slack-mcp--protocol nil)
  (let* ((result (mcp-slack--rpc
                  "initialize"
                  '((protocolVersion . "2025-06-18")
                    (capabilities . #s(hash-table))
                    (clientInfo . ((name . "emacs-slack-mcp") (version . "0.1.0"))))))
         (version (alist-get 'protocolVersion result)))
    (unless (member version '("2025-06-18" "2025-03-26"))
      (error "Unsupported Slack MCP protocol version"))
    (setq emacs-slack-mcp--protocol version)
    (condition-case err
        (mcp-slack--rpc "notifications/initialized" nil t)
      (error
       (setq emacs-slack-mcp--protocol nil emacs-slack-mcp--session nil)
       (signal (car err) (cdr err))))
    (message "Slack MCP connected (%s)" version)))

(defun mcp-slack--show (result)
  (with-current-buffer (get-buffer-create "*Slack MCP*")
    (let ((inhibit-read-only t))
      (erase-buffer)
      (let ((print-length nil) (print-level nil))
        (pp result (current-buffer)))
      (goto-char (point-min))
      (special-mode))
    (display-buffer (current-buffer))))

;;;###autoload
(defun mcp-slack-list-tools ()
  "Display Slack's available MCP tools and input schemas."
  (interactive)
  (unless emacs-slack-mcp--protocol (user-error "Connect to Slack MCP first"))
  (mcp-slack--show (mcp-slack--rpc "tools/list")))

;;;###autoload
(defun mcp-slack-call-tool (name arguments)
  "Call Slack MCP tool NAME with ARGUMENTS as a JSON object string."
  (interactive "sSlack MCP tool: \nsArguments (JSON object): ")
  (unless emacs-slack-mcp--protocol (user-error "Connect to Slack MCP first"))
  (let ((parsed (json-parse-string arguments)))
    (unless (hash-table-p parsed) (user-error "Arguments must be a JSON object"))
    (mcp-slack--show
     (mcp-slack--rpc "tools/call" `((name . ,name) (arguments . ,parsed))))))

(provide 'emacs-slack-mcp)

;;; emacs-slack-mcp.el ends here
