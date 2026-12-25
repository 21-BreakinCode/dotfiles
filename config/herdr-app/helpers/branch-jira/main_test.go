package main

import (
	"context"
	"encoding/json"
	"os"
	osuser "os/user"
	"path/filepath"
	"strings"
	"testing"
)

var testCreds = creds{"https://example.atlassian.net", "me@example.com", "test-token"}

type sent struct {
	method, path string
	body         Obj
}

func mock(t *testing.T, f func(r sent) (int, any)) *[]sent {
	oldT, oldR := transport, readCreds
	t.Cleanup(func() { transport, readCreds = oldT, oldR })
	readCreds = func() (creds, error) { return testCreds, nil }
	log := &[]sent{}
	transport = func(_ context.Context, c creds, method, path string, payload []byte) (int, []byte, error) {
		if c != testCreds {
			t.Fatalf("unexpected creds")
		}
		r := sent{method: method, path: path}
		if payload != nil {
			if err := json.Unmarshal(payload, &r.body); err != nil {
				t.Fatal(err)
			}
		}
		*log = append(*log, r)
		status, body := f(r)
		b, _ := json.Marshal(body)
		return status, b, nil
	}
	return log
}

func raw(key, summary string) Obj {
	return Obj{"id": "100", "key": key, "fields": Obj{
		"summary": summary, "created": "2026-01-02T03:04:05.000+0800", "updated": "2026-01-02T03:04:05.000+0800",
		"status":   Obj{"id": "3", "name": "In Progress", "statusCategory": Obj{"key": "indeterminate"}},
		"priority": Obj{"name": "High"}, "assignee": Obj{"accountId": "a1", "displayName": "Ann"},
		"project": Obj{"key": "CR", "name": "Creative"}, "labels": []any{"bug"}, "issuetype": Obj{"name": "Story"},
		"description": Obj{"type": "doc", "content": []any{Obj{"type": "paragraph", "content": []any{Obj{"type": "text", "text": "Why"}}}}},
		"parent":      Obj{"key": "CR-1", "fields": Obj{"summary": "Epic"}},
		"subtasks":    []any{Obj{"id": "101", "key": "CR-8", "fields": Obj{"summary": "Part", "status": Obj{"name": "Done", "statusCategory": Obj{"key": "done"}}}}},
	}}
}

// A board named "AB Kanban" (id 7) whose issue search answers with `issues`.
func mockBoard(t *testing.T, issues func(r sent) (int, any)) *[]sent {
	return mock(t, func(r sent) (int, any) {
		switch {
		case strings.HasPrefix(r.path, "/rest/agile/1.0/board?"):
			return 200, Obj{"values": []any{Obj{"id": 9, "name": "AB Kanban board"}, Obj{"id": 7, "name": "AB Kanban"}}}
		case r.path == "/rest/agile/1.0/board/7/configuration":
			return 200, Obj{
				"subQuery": Obj{"query": "fixVersion is EMPTY"},
			}
		case strings.HasPrefix(r.path, "/rest/agile/1.0/board/7/issue?"):
			return issues(r)
		}
		t.Fatalf("unexpected %s %s", r.method, r.path)
		return 0, nil
	})
}

func TestAMissingKeySearchIsNoMatch(t *testing.T) {
	mockBoard(t, func(r sent) (int, any) {
		return 400, Obj{"errorMessages": []any{"The issue key 'ZZ-1' for field 'key' is invalid."}}
	})
	out, err := handle(context.Background(), Request{Action: "board", Board: "AB Kanban", Search: "ZZ-1"})
	if err != nil || len(array(object(out)["items"])) != 0 {
		t.Fatalf("got %v %v", out, err)
	}
	if _, err := handle(context.Background(), Request{Action: "board", Board: "AB Kanban", Search: "text"}); err == nil || !strings.Contains(err.Error(), "is invalid") {
		t.Fatalf("expected Jira's message, got %v", err)
	}
}

func TestResolveDropsUnknownKeysAndPaginatesComments(t *testing.T) {
	log := mock(t, func(r sent) (int, any) {
		switch {
		case strings.HasPrefix(r.path, "/rest/api/3/issue/CR-7/comment?startAt=0&"):
			return 200, Obj{"total": 2, "comments": []any{Obj{"id": "c1", "author": Obj{"displayName": "Bob"}, "body": Obj{"type": "doc", "content": []any{}}}}}
		case strings.HasPrefix(r.path, "/rest/api/3/issue/CR-7/comment?startAt=1&"):
			return 200, Obj{"total": 2, "comments": []any{Obj{"id": "c2", "author": Obj{"displayName": "Cam"}}}}
		case strings.HasPrefix(r.path, "/rest/api/3/issue/CR-7?"):
			return 200, raw("CR-7", "Fix")
		}
		return 404, Obj{"errorMessages": []any{"Issue does not exist or you do not have permission to see it."}}
	})
	out, err := handle(context.Background(), Request{Action: "resolve", Identifiers: []string{"CR-7", "FIX-123", "not-an-id", "../x"}})
	if err != nil {
		t.Fatal(err)
	}
	items := array(object(out)["items"])
	if len(items) != 1 || len(*log) != 4 {
		t.Fatalf("items %v, %d requests", items, len(*log))
	}
	issue := object(items[0])
	comments := array(issue["comments"])
	if len(comments) != 2 || object(comments[0])["url"] != "https://example.atlassian.net/browse/CR-7?focusedCommentId=c1" ||
		issue["description"] != "Why" || object(issue["parent"])["identifier"] != "CR-1" || len(array(issue["children"])) != 1 ||
		object(object(array(issue["children"])[0])["state"])["type"] != "completed" {
		t.Fatalf("issue %v", issue)
	}
	if _, err := handle(context.Background(), Request{Action: "detail", Identifier: "FIX-123"}); err == nil || !strings.Contains(err.Error(), "not found") {
		t.Fatalf("expected not found, got %v", err)
	}
}

func TestCommentSendsADFAndCredentialErrorsSayWhatToDo(t *testing.T) {
	log := mock(t, func(r sent) (int, any) { return 201, Obj{"id": "c9"} })
	out, err := handle(context.Background(), Request{Action: "comment", Issue: "CR-7", Body: "hi"})
	if err != nil || object(out)["id"] != "c9" {
		t.Fatalf("%v %v", out, err)
	}
	if r := (*log)[0]; r.method != "POST" || r.path != "/rest/api/3/issue/CR-7/comment" || object(r.body["body"])["type"] != "doc" {
		t.Fatalf("request %+v", r)
	}
	for _, bad := range []Request{{Action: "comment", Issue: "CR-7", Body: " "}, {Action: "comment", Issue: "../myself", Body: "x"}, {Action: "update", Issue: "CR-7"}} {
		if _, err := handle(context.Background(), bad); err == nil {
			t.Errorf("%+v: expected an error", bad)
		}
	}
	readCreds = func() (creds, error) { return creds{}, missingCreds }
	if _, err := handle(context.Background(), Request{Action: "viewer"}); err == nil || !strings.Contains(err.Error(), "atlassian_api_token") {
		t.Fatalf("expected missing creds, got %v", err)
	}
	readCreds = func() (creds, error) { return testCreds, nil }
	transport = func(context.Context, creds, string, string, []byte) (int, []byte, error) {
		return 401, []byte(`{}`), nil
	}
	if _, err := handle(context.Background(), Request{Action: "viewer"}); err == nil || !strings.Contains(err.Error(), "rejected") {
		t.Fatalf("expected rejected, got %v", err)
	}
}

func fakeVault(t *testing.T, script string) {
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "vault"), []byte("#!/bin/sh\n"+script), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", dir+":/usr/bin:/bin")
	t.Setenv("VAULT_ADDR", "https://vault.example.com")
}

func TestLoadCredsReadsTheUsersVaultSecret(t *testing.T) {
	account, err := osuser.Current()
	if err != nil {
		t.Fatal(err)
	}
	fakeVault(t, `[ "$*" = "kv get -format=json secret/project/cs/common/`+account.Username+`" ] || exit 1
[ "$VAULT_ADDR" = https://vault.example.com ] || exit 1
echo '{"data":{"data":{"atlassian_email":"me@x","atlassian_api_token":"secret"}}}'
`)
	want := creds{"https://appier.atlassian.net", "me@x", "secret"}
	if c, err := loadCreds(); err != nil || c != want {
		t.Fatalf("got %v", err)
	}

	shell := filepath.Join(t.TempDir(), "shell.sh")
	script := "#!/bin/sh\nVAULT_ADDR=https://vault.example.com\necho Welcome back\neval \"$2\"\n"
	if err := os.WriteFile(shell, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("VAULT_ADDR", "")
	t.Setenv("SHELL", shell)
	if c, err := loadCreds(); err != nil || c != want {
		t.Fatalf("with VAULT_ADDR only in the login shell: got %v", err)
	}
}

func TestLoadCredsSaysWhyVaultFailed(t *testing.T) {
	fakeVault(t, "echo '* permission denied' >&2; exit 2\n")
	if _, err := loadCreds(); err == nil || !strings.Contains(err.Error(), "Vault could not be read") || !strings.Contains(err.Error(), "permission denied") {
		t.Fatalf("expected Vault's reason, got %v", err)
	}
	fakeVault(t, `echo '{"data":{"data":{"atlassian_email":"me@x"}}}'`)
	if _, err := loadCreds(); err != missingCreds {
		t.Fatalf("expected missing creds, got %v", err)
	}
}

func TestADFToMarkdown(t *testing.T) {
	p := func(kids ...any) Obj { return Obj{"type": "paragraph", "content": kids} }
	tx := func(s string, marks ...any) Obj { return Obj{"type": "text", "text": s, "marks": marks} }
	doc := Obj{"type": "doc", "content": []any{
		Obj{"type": "heading", "attrs": Obj{"level": 2.0}, "content": []any{tx("Goal")}},
		p(tx("see "), tx("docs", Obj{"type": "link", "attrs": Obj{"href": "https://d"}}), tx(" "), tx("now", Obj{"type": "strong"}),
			Obj{"type": "hardBreak"}, Obj{"type": "mention", "attrs": Obj{"text": "@Ann"}}, tx(" "), tx("x()", Obj{"type": "code"})),
		Obj{"type": "bulletList", "content": []any{Obj{"type": "listItem", "content": []any{p(tx("one"))}}, Obj{"type": "listItem", "content": []any{p(tx("two"))}}}},
		Obj{"type": "orderedList", "content": []any{Obj{"type": "listItem", "content": []any{p(tx("first"))}}}},
		Obj{"type": "codeBlock", "attrs": Obj{"language": "go"}, "content": []any{tx("a := 1")}},
		Obj{"type": "panel", "content": []any{p(tx("inside a panel"))}},
		Obj{"type": "somethingNew", "content": []any{tx("kept")}},
	}}
	want := "## Goal\n\nsee [docs](https://d) **now**\n@Ann `x()`\n\n- one\n- two\n\n1. first\n\n```go\na := 1\n```\n\ninside a panel\n\nkept"
	if got := adfToMarkdown(doc); got != want {
		t.Fatalf("got\n%s\nwant\n%s", got, want)
	}
	if adfToMarkdown(nil) != "" {
		t.Fatal("nil description")
	}
}

func TestMarkdownToADF(t *testing.T) {
	got, _ := json.Marshal(markdownToADF("Hello\nthere\n\n```sh\nmake test\n```\nbye"))
	want := `{"content":[{"content":[{"text":"Hello","type":"text"},{"type":"hardBreak"},{"text":"there","type":"text"}],"type":"paragraph"},{"attrs":{"language":"sh"},"content":[{"text":"make test","type":"text"}],"type":"codeBlock"},{"content":[{"text":"bye","type":"text"}],"type":"paragraph"}],"type":"doc","version":1}`
	if string(got) != want {
		t.Fatalf("got %s", got)
	}
}

func TestBoardReturnsStoryFromParentChildLink(t *testing.T) {
	link := func(kind, key, summary, category string) Obj {
		return Obj{"type": Obj{"name": kind}, "inwardIssue": Obj{"key": key, "fields": Obj{
			"summary": summary, "issuetype": Obj{"name": "Story"}, "status": Obj{"name": "In Progress", "statusCategory": Obj{"key": category}}}}}
	}
	task := raw("AB-12", "Task")
	object(task["fields"])["issuelinks"] = []any{
		link("Relates", "CR-9", "Other", "new"),
		link("Parent-Child", "AB-10", "Hooks", "indeterminate"),
		link("Parent-Child", "AB-11", "Second", "new"),
	}
	log := mockBoard(t, func(r sent) (int, any) {
		return 200, Obj{"issues": []any{task, raw("CR-5", "Alone")}}
	})
	out, err := handle(context.Background(), Request{Action: "board", Board: "AB Kanban"})
	if err != nil {
		t.Fatal(err)
	}
	if issues := (*log)[2].path; !strings.Contains(issues, "issuelinks") {
		t.Fatalf("issue request %q lacks issuelinks", issues)
	}
	items := array(object(out)["items"])
	story := object(object(items[0])["story"])
	if story["identifier"] != "AB-10" || story["title"] != "Hooks" || object(story["state"])["type"] != "started" || object(story["type"])["name"] != "Story" {
		t.Fatalf("story %v", story)
	}
	if lone, _ := json.Marshal(object(items[1])["story"]); string(lone) != "null" {
		t.Fatalf("lone item story %v", object(items[1])["story"])
	}
}

func TestBoardReadsMyIssuesThroughItsFilter(t *testing.T) {
	log := mockBoard(t, func(r sent) (int, any) {
		return 200, Obj{"issues": []any{raw("AB-1", "One")}, "total": 1}
	})
	out, err := handle(context.Background(), Request{Action: "board", Board: "ab kanban", Search: "smoke"})
	if err != nil {
		t.Fatal(err)
	}
	issues := (*log)[2].path
	for _, want := range []string{"assignee+%3D+currentUser%28%29", "fixVersion+is+EMPTY", "text+~+%22smoke%22", "issuelinks"} {
		if !strings.Contains(issues, want) {
			t.Fatalf("issue request %q lacks %q", issues, want)
		}
	}
	if items := array(object(out)["items"]); len(items) != 1 || object(items[0])["identifier"] != "AB-1" {
		t.Fatalf("items %v", items)
	}
}

func TestBoardWithAnUnknownNameSaysSo(t *testing.T) {
	mock(t, func(r sent) (int, any) { return 200, Obj{"values": []any{}} })
	_, err := handle(context.Background(), Request{Action: "board", Board: "Nope"})
	if err == nil || !strings.Contains(err.Error(), `No Jira board named "Nope"`) {
		t.Fatalf("err %v", err)
	}
}
