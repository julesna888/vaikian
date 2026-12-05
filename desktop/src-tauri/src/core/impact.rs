use super::last_component;
use serde::Serialize;
use std::collections::{HashMap, HashSet};
use sysinfo::{ProcessRefreshKind, ProcessesToUpdate, System, UpdateKind};

/// Una sessione di un assistente in esecuzione, sommata a tutto quello che ha avviato (server, hook, comandi).
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct AgentLoad {
    pub id: u32,
    pub tool: &'static str,
    /// Quota di tutto il processore del computer, 0…100.
    pub cpu: f64,
    pub memory: u64,
    pub processes: usize,
    pub folder: String,
}

/// Un processo in esecuzione. `cpu` è la percentuale di un singolo core.
pub struct Proc {
    pub pid: u32,
    pub parent: u32,
    pub cpu: f64,
    pub memory: u64,
    pub command: String,
}

fn assistant(command: &str) -> Option<&'static str> {
    // fuori dal conto: il ponte per Chrome e le domande sui limiti fatte da VAIKIAN
    if command.contains("--chrome-native-host") || command.contains("/usage") {
        return None;
    }
    // il programma è la parte prima della prima opzione; i percorsi possono avere spazi
    let program = command.split(" -").next().unwrap_or(command);
    // maiuscole comprese: "Claude" è l'app per computer, non l'assistente nel terminale
    let name = last_component(program);
    let name = name.strip_suffix(".exe").unwrap_or(name);
    [("claude", "claude"), ("codex", "codex"), ("agy", "antigravity"), ("gemini", "gemini"), ("qwen", "qwen"), ("opencode", "opencode"), ("copilot", "copilot"), ("amp", "amp")]
        .into_iter()
        .find(|(n, _)| *n == name)
        .map(|(_, tool)| tool)
}

pub fn group_processes(list: &[Proc], cores: usize) -> Vec<AgentLoad> {
    let rows: HashMap<u32, (&Proc, Option<&'static str>)> = list.iter().map(|p| (p.pid, (p, assistant(&p.command)))).collect();
    let mut children: HashMap<u32, Vec<u32>> = HashMap::new();
    for p in list {
        children.entry(p.parent).or_default().push(p.pid);
    }
    let has_assistant_above = |pid: u32| {
        let mut seen = HashSet::from([pid]);
        let mut next = rows.get(&pid).map(|r| r.0.parent);
        while let Some((p, row)) = next.and_then(|p| rows.get(&p).map(|r| (p, r))) {
            if !seen.insert(p) {
                break;
            }
            if row.1.is_some() {
                return true;
            }
            next = Some(row.0.parent);
        }
        false
    };
    let mut loads: Vec<AgentLoad> = rows
        .iter()
        .filter_map(|(&pid, row)| {
            let tool = row.1.filter(|_| !has_assistant_above(pid))?;
            let (mut queue, mut seen) = (vec![pid], HashSet::new());
            let (mut cpu, mut memory) = (0.0, 0);
            while let Some(p) = queue.pop() {
                let Some(r) = rows.get(&p) else { continue };
                if !seen.insert(p) {
                    continue;
                }
                cpu += r.0.cpu;
                memory += r.0.memory;
                queue.extend(children.get(&p).into_iter().flatten());
            }
            Some(AgentLoad { id: pid, tool, cpu: (cpu / cores.max(1) as f64).min(100.0), memory, processes: seen.len(), folder: String::new() })
        })
        .collect();
    loads.sort_by(|a, b| b.cpu.total_cmp(&a.cpu).then(b.memory.cmp(&a.memory)).then(a.id.cmp(&b.id)));
    loads
}

/// Misura adesso: quali assistenti girano, quanto pesano e in quale cartella lavorano.
pub fn read_impact() -> Vec<AgentLoad> {
    let kind = ProcessRefreshKind::nothing().with_cpu().with_memory().with_cmd(UpdateKind::Always).with_cwd(UpdateKind::Always).without_tasks();
    let mut system = System::new();
    system.refresh_processes_specifics(ProcessesToUpdate::All, true, kind);
    // il processore si misura come differenza fra due letture
    std::thread::sleep(sysinfo::MINIMUM_CPU_UPDATE_INTERVAL.max(std::time::Duration::from_millis(500)));
    system.refresh_processes_specifics(ProcessesToUpdate::All, true, kind);
    let list: Vec<Proc> = system
        .processes()
        .values()
        .filter(|p| p.thread_kind().is_none())
        .map(|p| Proc {
            pid: p.pid().as_u32(),
            parent: p.parent().map_or(0, |x| x.as_u32()),
            cpu: p.cpu_usage() as f64,
            memory: p.memory(),
            command: p.cmd().iter().map(|a| a.to_string_lossy()).collect::<Vec<_>>().join(" "),
        })
        .collect();
    let cores = std::thread::available_parallelism().map_or(1, |n| n.get());
    let mut loads = group_processes(&list, cores);
    for load in &mut loads {
        if let Some(cwd) = system.process(sysinfo::Pid::from_u32(load.id)).and_then(|p| p.cwd()) {
            load.folder = last_component(&cwd.to_string_lossy()).into();
        }
    }
    loads
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sums_each_session_with_what_it_started() {
        let ps = "100 1 4.0 1000 /Applications/Claude.app/Contents/MacOS/Claude
200 100 0.0 10 /Applications/Claude.app/Contents/Helpers/disclaimer --pgroup -- /x/Application Support/claude --verbose
300 200 20.0 2000 /x/Application Support/claude.app/Contents/MacOS/claude --verbose
301 300 40.0 3000 node /y/bundle.js
302 301 10.0 500 /venv/_bundled/claude --output-format json
400 1 8.0 4000 node /usr/local/bin/gemini
500 1 50.0 9000 /usr/local/bin/claude -p /usage --output-format json
600 1 1.0 100 /n/claude.exe --chrome-native-host";
        let list: Vec<Proc> = ps
            .lines()
            .map(|line| {
                let f: Vec<&str> = line.splitn(5, ' ').collect();
                Proc { pid: f[0].parse().unwrap(), parent: f[1].parse().unwrap(), cpu: f[2].parse().unwrap(), memory: f[3].parse::<u64>().unwrap() * 1024, command: f[4].into() }
            })
            .collect();
        let loads = group_processes(&list, 10);
        // 100 è l'app per computer "Claude": non conta
        assert_eq!(loads.iter().map(|l| l.id).collect::<Vec<_>>(), [300, 400]);
        assert_eq!(loads[0].tool, "claude");
        assert!((loads[0].cpu - 7.0).abs() < 0.001);
        assert_eq!((loads[0].memory, loads[0].processes), (5500 * 1024, 3));
        assert_eq!(loads[1].tool, "gemini");
    }
}
