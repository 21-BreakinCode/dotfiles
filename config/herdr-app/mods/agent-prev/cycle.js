// Copy of agent-next/cycle.js: Herdr refuses imports from outside a mod's folder, symlinks too. Edit both.
// cmd-] / cmd-[ without stopping on agents whose machine is offline.
// agent.next can't skip them: Herdr appends every agent a mod leaves out of setAgentOrder.
// shortcut: walks agents() (space, tab, pane order), not the sidebar's published order; they match unless the sidebar regroups agents.
import { agents, machines, run, props, closeOverlay, checking } from "herdr";

const machineOf = (address) => (address.includes("/") ? address.split("/")[0] : null);

export function focusReachableAgent(step) {
  if (checking()) return;
  closeOverlay(props().overlay);
  const offlineMachines = new Set(
    machines().filter((machine) => machine.name && machine.layout === "unavailable").map((machine) => machine.name),
  );
  const allAgents = agents();
  const focusedIndex = allAgents.findIndex((agent) => agent.focused);
  const startIndex = focusedIndex >= 0 ? focusedIndex : step > 0 ? -1 : allAgents.length;
  for (let offset = 1; offset <= allAgents.length; offset++) {
    const index = (((startIndex + step * offset) % allAgents.length) + allAgents.length) % allAgents.length;
    const candidate = allAgents[index];
    if (!offlineMachines.has(machineOf(candidate.address))) {
      run("agent.focus", { terminal: candidate.address });
      return;
    }
  }
}
