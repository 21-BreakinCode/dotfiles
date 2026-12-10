// Opened by cmd-] (mod.open:agent-next): show the next agent on a reachable machine, then close.
import { View, div } from "gpui-kit";
import { focusReachableAgent } from "./cycle.js";

export default class AgentNext extends View {
  init() {
    focusReachableAgent(1);
  }

  render() {
    return div();
  }
}
