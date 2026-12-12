// cmd-] / cmd-[ in the sidebar's own order, skipping agents whose machine is offline.
// Herdr's agent.next stops on them: setAgentOrder appends every agent a mod leaves out.
// Module scope on purpose: Herdr also keeps one last-published order for the whole app.
import { setAgentOrder, focused, agents, machines, run } from "herdr";

let publishedOrder = [];

export function publishAgentOrder(order) {
  publishedOrder = order;
  setAgentOrder(order);
}

const machineOf = (address) => (address.includes("/") ? address.split("/")[0] : null);

export function focusReachableAgent(step) {
  if (publishedOrder.length === 0) return;
  const offlineMachines = new Set(
    machines().filter((machine) => machine.name && machine.layout === "unavailable").map((machine) => machine.name),
  );
  const currentAddress = focused()?.agent ?? agents().find((agent) => agent.focused)?.address;
  // The current agent stays in the order even when its machine went offline, so Next from it lands on its neighbor.
  const currentIndex = publishedOrder.indexOf(currentAddress);
  const startIndex = currentIndex >= 0 ? currentIndex : step > 0 ? -1 : publishedOrder.length;
  for (let offset = 1; offset <= publishedOrder.length; offset++) {
    const index = (((startIndex + step * offset) % publishedOrder.length) + publishedOrder.length) % publishedOrder.length;
    const candidate = publishedOrder[index];
    if (candidate === currentAddress) return;
    if (!offlineMachines.has(machineOf(candidate))) {
      run("agent.focus", { terminal: candidate });
      return;
    }
  }
}
