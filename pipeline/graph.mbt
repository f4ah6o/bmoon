///|
fn has_self_edge(edges : Map[String, Array[String]], node : String) -> Bool {
  match edges.get(node) {
    Some(nbrs) => nbrs.contains(node)
    None => false
  }
}

///|
/// Build a deterministic module dependency graph and compute strongly connected
/// components (Tarjan's algorithm) to detect cyclic dependencies.
pub fn build_dep_graph(modules : Array[@ir.Module]) -> DepGraph {
  let local_set : Map[String, Bool] = Map([])
  let nodes : Array[String] = []
  for m in modules {
    if !local_set.contains(m.name) {
      local_set[m.name] = true
      nodes.push(m.name)
    }
  }
  nodes.sort()
  let edges : Map[String, Array[String]] = Map([])
  for n in nodes {
    edges[n] = []
  }
  for m in modules {
    let seen : Map[String, Bool] = Map([])
    let nbrs : Array[String] = []
    match edges.get(m.name) {
      Some(prev) =>
        for p in prev {
          if !seen.contains(p) {
            seen[p] = true
            nbrs.push(p)
          }
        }
      None => ()
    }
    for imp in m.imports {
      if local_set.contains(imp) && !seen.contains(imp) {
        seen[imp] = true
        nbrs.push(imp)
      }
    }
    nbrs.sort()
    edges[m.name] = nbrs
  }

  // Tarjan's SCC algorithm
  let index_map : Map[String, Int32] = Map([])
  let lowlink : Map[String, Int32] = Map([])
  let on_stack : Map[String, Bool] = Map([])
  let stack : Array[String] = []
  let sccs : Array[Array[String]] = []
  let next_index : Ref[Int32] = { val: 0, }

  fn strongconnect(v : String) -> Unit {
    let idx = next_index.val
    next_index.val = idx + 1
    index_map[v] = idx
    lowlink[v] = idx
    stack.push(v)
    on_stack[v] = true
    let nbrs = match edges.get(v) {
      Some(ns) => ns
      None => []
    }
    for w in nbrs {
      match index_map.get(w) {
        None => {
          strongconnect(w)
          let lv = lowlink.get(v).unwrap_or(idx)
          let lw = lowlink.get(w).unwrap_or(idx)
          if lw < lv {
            lowlink[v] = lw
          }
        }
        Some(wi) =>
          if on_stack.get(w).unwrap_or(false) {
            let lv = lowlink.get(v).unwrap_or(idx)
            if wi < lv {
              lowlink[v] = wi
            }
          }
      }
    }
    if lowlink.get(v).unwrap_or(-1) == index_map.get(v).unwrap_or(-2) {
      let comp : Array[String] = []
      while stack.length() > 0 {
        let w = stack.pop().unwrap()
        on_stack[w] = false
        comp.push(w)
        if w == v {
          break
        }
      }
      comp.sort()
      sccs.push(comp)
    }
  }

  for v in nodes {
    if !index_map.contains(v) {
      strongconnect(v)
    }
  }

  let cycles : Array[Array[String]] = []
  for comp in sccs {
    if comp.length() > 1 ||
      (comp.length() == 1 && has_self_edge(edges, comp[0])) {
      cycles.push(comp)
    }
  }
  { nodes, edges, sccs, cycles, }
}
