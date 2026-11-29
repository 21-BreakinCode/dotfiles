// The Branch tab: Git's graph of the checked-out branch and the default branches.
import { div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { theme } from "herdr";
import { TEXT, Message, codeFont } from "./ui.js";

const GRAPH_CELL_WIDTH = 10;
const COMMIT_LINE_HEIGHT = 28;
// Shorter, so Git's connector characters (| / \\) still meet the commit rows.
const CONNECTOR_LINE_HEIGHT = 16;
const LANE_LINE_WIDTH = 1.5;

// Git draws one lane every two characters, so the column picks the colour.
// A `|` becomes a full-height line, so a lane reads as one line across rows.
function GraphCell(character, column) {
  const t = theme();
  const laneColors = [t.ansi4, t.ansi2, t.ansi5, t.ansi3, t.ansi6, t.ansi1];
  const color = laneColors[Math.floor(column / 2) % laneColors.length];
  const cell = div().w(GRAPH_CELL_WIDTH).h_full().flex_none().flex().items_center().justify_center();
  if (character === "|") return cell.child(div().w(LANE_LINE_WIDTH).h_full().bg(color));
  return cell.text_color(color).child(character === "*" ? "●" : character);
}

// Every row gets the widest graph's width, so the subjects line up.
function GraphCells(graph, columns) {
  return h_flex()
    .w(columns * GRAPH_CELL_WIDTH)
    .h_full()
    .flex_none()
    .font_family(codeFont())
    .children([...graph].map(GraphCell));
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

function GraphLine({ graph, hash, subject, labels }, index, columns) {
  const row = h_flex()
    .id(`branch-line-${index}`)
    .flex_none()
    .h(hash ? COMMIT_LINE_HEIGHT : CONNECTOR_LINE_HEIGHT)
    .gap(8)
    .items_center()
    .text_size(TEXT.small)
    .child(GraphCells(graph, columns));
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
    const graphColumns = Math.max(0, ...info.lines.map((line) => line.graph.length));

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
      .child(
        v_flex()
          .flex_none()
          .px(10)
          .py(4)
          .children(info.lines.map((line, index) => GraphLine(line, index, graphColumns))),
      )
      .children(info.notes.map((note) => Message(note)));
  },
};
