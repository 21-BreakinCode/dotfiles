// The Branch tab: Git's graph of the checked-out branch and the default branches.
import { div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { theme } from "herdr";
import { TEXT, Message, codeFont } from "./ui.js";

const GRAPH_CELL_WIDTH = 10;
const COMMIT_LINE_HEIGHT = 28;
// Shorter, so Git's connector characters (| / \\) still meet the commit rows.
const CONNECTOR_LINE_HEIGHT = 16;

// Git draws one lane every two characters, so the column picks the colour.
function GraphCells(graph) {
  const t = theme();
  const laneColors = [t.ansi4, t.ansi2, t.ansi5, t.ansi3, t.ansi6, t.ansi1];
  return h_flex()
    .flex_none()
    .font_family(codeFont())
    .children(
      [...graph].map((character, column) =>
        div()
          .w(GRAPH_CELL_WIDTH)
          .flex_none()
          .text_color(laneColors[Math.floor(column / 2) % laneColors.length])
          .child(character === "*" ? "●" : character),
      ),
    );
}

function RefLabel(name) {
  const t = theme();
  return div()
    .flex_none()
    .max_w(120)
    .truncate()
    .px(6)
    .py(1)
    .rounded(5)
    .bg(t.raised)
    .text_size(TEXT.caption)
    .text_color(name === "HEAD" ? t.accent : t.foreground)
    .child(name);
}

function GraphLine({ graph, hash, subject, labels }, index) {
  const row = h_flex()
    .id(`branch-line-${index}`)
    .flex_none()
    .h(hash ? COMMIT_LINE_HEIGHT : CONNECTOR_LINE_HEIGHT)
    .gap(8)
    .items_center()
    .text_size(TEXT.small)
    .child(GraphCells(graph));
  if (!hash) return row;
  return row
    .child(h_flex().flex_none().gap(4).children(labels.map(RefLabel)))
    .child(div().flex_1().min_w(0).truncate().child(subject));
}

export const branchMethods = {
  renderBranch() {
    const t = theme();
    const list = v_flex().id("branch-tree").flex_1().min_h(0).overflow_y_scrollbar().p(6);
    if (this.branchError) return list.child(Message(this.branchError, true));
    if (this.error) return list.child(Message(this.error, true));
    if (this.root && !this.hasHead) return list.child(Message("No commits yet"));
    const info = this.branchInfo;
    if (!info) return list.child(Message("Loading branch…"));

    return list
      .child(
        h_flex()
          .flex_none()
          .px(8)
          .py(6)
          .mb(4)
          .gap(8)
          .items_center()
          .border_b(1)
          .border_color(t.border)
          .child(
            div().flex_1().min_w(0).truncate().font_medium().child(info.branch ?? "detached"),
          )
          .child(
            div().flex_none().text_size(TEXT.caption).text_color(t.dim).child(`HEAD ${info.short}`),
          ),
      )
      .child(v_flex().flex_none().px(10).py(4).children(info.lines.map(GraphLine)))
      .children(info.notes.map((note) => Message(note)));
  },
};
