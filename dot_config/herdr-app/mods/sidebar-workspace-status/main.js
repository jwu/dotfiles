import { View, div, svg } from "gpui-kit";
import { h_flex } from "gpui-base";
import { checking, focused, hc, layout, panes, run, spaces, theme, updates } from "herdr";

const icon = (name, size = 13) => svg(`mods/workspace-chrome/${name}.svg`).size(size).flex_none();

function ipFromTarget(target) {
  if (typeof target !== "string") return null;
  const address = target.trim().replace(/^ssh:\/\//i, "").split("@").at(-1);
  const host = /^\[([^\]]+)\](?::\d+)?$/.exec(address)?.[1] ?? address;
  if (/^[\da-f.]*:[\da-f.]*:[\da-f.:]*(?:%[\w.-]+)?$/i.test(host)) return host;
  const ipv4 = /^(\d{1,3}(?:\.\d{1,3}){3})(?::\d+)?$/.exec(host)?.[1];
  return ipv4 && ipv4.split(".").every(part => Number(part) <= 255) ? ipv4 : null;
}

export default class SidebarWorkspaceStatus extends View {
  init(_props, cx) {
    this.machineIps = new Map();
    if (checking()) return;
    const refresh = async (cx) => {
      try {
        const result = await hc(["machine", "ls", "--json"]);
        if (result.code !== 0) return;
        const { machines } = JSON.parse(result.stdout);
        this.machineIps = new Map(machines.filter(machine => !machine.temporary)
          .map(machine => [machine.name, ipFromTarget(machine.target)]));
        cx.notify();
      } catch {
        // A failed local lookup leaves the last addresses available.
      }
    };
    cx.spawn(refresh);
    cx.timer.every(60000, (cx) => cx.spawn(refresh));
  }

  render() {
    const t = theme();
    const space = spaces().find(s => s.active);
    const machine = space?.machine ?? "Local";
    const ip = this.machineIps.get(space?.machine);
    const label = ip ?? machine;
    const machineTooltip = ip ? `${machine} · ${ip}` : machine;
    const pane = focused()?.pane;
    const branch = space?.branch || (pane && panes().find(p => p.pane === pane)?.branch);
    const width = layout()?.children?.find(node => node.id === "sidebar")?.size?.px ?? 268;
    const machineIcon = svg(`mods/sidebar-spaces/${space?.machine ? "pc-case" : "monitor-pc"}.svg`).size(16).flex_none();
    const settings = h_flex().id("footer-herdr-settings").relative().h(26).min_w(22).px(4).flex_none()
      .items_center().justify_center().rounded(6).text_color(t.dim).cursor_pointer().tooltip("Herdr Settings")
      .hover(s => s.bg(t.hover).text_color(t.foreground)).on_click(() => run("app.settings"))
      .child(icon("settings", 14))
      .when(Boolean(updates()?.app?.ready), el => el.child(div().absolute().top(3).right(3).size(5).rounded_full().bg(t.accent)));
    const footer = h_flex().size_full().items_center().bg(t.chrome).border_t(1).border_color(t.border)
      .text_size(11.5).text_color(t.muted);
    if (width < 160) {
      const summary = [machineTooltip, branch].filter(Boolean).join(" · ");
      return footer.justify_center().child(div().size(22).flex().items_center().justify_center()
        .tooltip(summary).child(machineIcon)).child(settings);
    }

    return footer.pl(10).pr(8).gap(8)
      .child(h_flex().flex_1().min_w(0).items_center().gap(8)
        .child(h_flex().min_w(0).gap(5).items_center()
          .when(Boolean(branch), el => el.max_w((width - 42) / 2))
          .tooltip(machineTooltip).child(machineIcon).child(div().min_w(0).truncate().child(label)))
        .when(Boolean(branch), el => el.child(h_flex().flex_1().min_w(0).gap(5).items_center().tooltip(branch)
          .child(icon("branch")).child(div().min_w(0).truncate().child(branch)))))
      .child(settings);
  }
}
