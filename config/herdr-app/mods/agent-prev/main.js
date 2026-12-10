// Opened by cmd-[ (mod.open:agent-prev): show the previous agent on a reachable machine, then close.
import { View, div } from "gpui-kit";
import { focusReachableAgent } from "./cycle.js";

export default class AgentPrev extends View {
  init() {
    focusReachableAgent(-1);
  }

  render() {
    return div();
  }
}
