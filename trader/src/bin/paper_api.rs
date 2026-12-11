//! Read-only paper API for the oculus-lite Flutter dashboard.
//! GET-only, loopback-only, no order placement.

use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::net::{TcpListener, TcpStream};

use oculus_backtester::Report;
use oculus_config_rs::load as load_params;
use oculus_execution::models::Side;

fn esc(s: &str) -> String {
    s.replace('\\', "\\\\").replace('"', "\\\"").replace('\n', "\\n")
}

fn n(v: f64) -> String {
    if v.is_finite() { format!("{v:.6}") } else { "0.0".to_owned() }
}

fn json(report: &Report, path: &str, config: &str) -> Result<String, String> {
    match path {
        "/api/status" => Ok(format!(
            "{{\"version\":1,\"equity\":{},\"mode\":\"paper\",\"trading_halted\":false,\"active_positions\":0,\"daily_pnl\":{},\"symbol\":\"SYNTH\"}}",
            n(report.final_equity), n(report.net_pnl)
        )),
        "/api/equity_curve" => {
            let rows: Vec<String> = report.equity_curve.iter().enumerate()
                .map(|(i, e)| format!("\"{i}\":{}", n(*e))).collect();
            Ok(format!("{{{}}}", rows.join(",")))
        }
        "/api/trades" => {
            let rows: Vec<String> = report.trade_rows.iter().map(|t| format!(
                "{{\"symbol\":\"SYNTH\",\"direction\":\"{}\",\"entry_time\":{},\"exit_time\":{},\"qty\":{},\"entry_price\":{},\"exit_price\":{},\"pnl\":{}}}",
                t.side.as_str(), t.entry_ts, t.exit_ts, n(t.qty), n(t.entry_price), n(t.exit_price), n(t.pnl)
            )).collect();
            Ok(format!("{{\"trades\":[{}],\"total\":{}}}", rows.join(","), rows.len()))
        }
        "/api/fills" => {
            let rows: Vec<String> = report.fill_rows.iter().map(|f| {
                let liq = match f.liquidity {
                    oculus_execution::models::Liquidity::Maker => "MAKER",
                    oculus_execution::models::Liquidity::Taker => "TAKER",
                };
                format!("{{\"order_id\":{},\"symbol\":\"SYNTH\",\"side\":\"{}\",\"qty\":{},\"price\":{},\"liquidity\":\"{}\",\"ts\":{}}}",
                    f.order_id, f.side.as_str(), n(f.qty), n(f.price), liq, f.ts)
            }).collect();
            Ok(format!("{{\"fills\":[{}]}}", rows.join(",")))
        }
        "/api/positions" => {
            let mut qty = 0.0f64;
            let mut cost = 0.0f64;
            for f in &report.fill_rows {
                let signed = if f.side == Side::Buy { f.qty } else { -f.qty };
                if qty.abs() > 1e-9 && qty.signum() != signed.signum() {
                    qty = 0.0;
                    cost = 0.0;
                }
                qty += signed;
                cost += f.notional();
            }
            if qty.abs() <= 1e-9 { return Ok("{\"positions\":[]}".to_owned()); }
            Ok(format!("{{\"positions\":[{{\"symbol\":\"SYNTH\",\"side\":\"{}\",\"qty\":{},\"avg_price\":{},\"unrealized\":0.0}}]}}",
                if qty > 0.0 { "LONG" } else { "SHORT" }, n(qty.abs()), n(cost / qty.abs())))
        }
        "/api/parameters" => {
            let text = fs::read_to_string(config).map_err(|e| e.to_string())?;
            let mut section = String::new();
            let mut rows = Vec::new();
            for line in text.lines() {
                let body = match line.split('#').next() { Some(b) => b.trim(), None => continue };
                if body.is_empty() { continue; }
                if let Some((key, value)) = body.split_once(':') {
                    if value.trim().is_empty() {
                        section = key.trim().to_owned();
                    } else {
                        rows.push(format!("{{\"category\":\"{}\",\"name\":\"{}\",\"value\":\"{}\"}}",
                            esc(&section), esc(key.trim()), esc(value.trim())));
                    }
                }
            }
            Ok(format!("{{\"parameters\":[{}]}}", rows.join(",")))
        }
        _ => Err("not found".to_owned()),
    }
}

fn handle(mut stream: TcpStream, report: &Report, config: &str) {
    let mut reader = BufReader::new(&mut stream);
    let mut line = String::new();
    if reader.read_line(&mut line).is_err() { return; }
    let mut headers = String::new();
    while reader.read_line(&mut headers).is_ok_and(|k| k > 0) {
        if headers.ends_with("\r\n\r\n") || headers.ends_with("\n\n") { break; }
    }
    let path = line.split_whitespace().nth(1).unwrap_or("/");
    let (code, body) = if !line.starts_with("GET ") {
        (405, "{\"error\":\"GET only\"}".to_owned())
    } else {
        match json(report, path, config) {
            Ok(body) => (200, body),
            Err(e) => (404, format!("{{\"error\":\"{}\"}}", esc(&e))),
        }
    };
    let reason = if code == 200 { "OK" } else if code == 405 { "Method Not Allowed" } else { "Not Found" };
    let response = format!("HTTP/1.1 {code} {reason}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n{body}", body.len());
    let _ = stream.write_all(response.as_bytes());
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let mut config = "config/params.yaml".to_owned();
    let mut data = "sample/".to_owned();
    let mut port = 8080u16;
    let mut i = 0;
    while i < args.len() {
        match args[i].as_str() {
            "--config" => { i += 1; config = args.get(i).cloned().unwrap_or(config); }
            "--data" => { i += 1; data = args.get(i).cloned().unwrap_or(data); }
            "--port" => { i += 1; port = args.get(i).and_then(|p| p.parse().ok()).unwrap_or(port); }
            _ => {}
        }
        i += 1;
    }
    let params = match load_params(&config) { Ok(p) => p, Err(e) => { eprintln!("error: {e}"); std::process::exit(1); } };
    let bars = match oculus_backtester::load_bars(&data) { Ok(b) => b, Err(e) => { eprintln!("error: {e}"); std::process::exit(1); } };
    let report = match oculus_backtester::run(&params, &bars) { Ok(r) => r, Err(e) => { eprintln!("error: {e}"); std::process::exit(1); } };
    let listener = match TcpListener::bind(("127.0.0.1", port)) { Ok(l) => l, Err(e) => { eprintln!("error: {e}"); std::process::exit(1); } };
    println!("oculus-lite paper API on http://127.0.0.1:{port} (read-only, loopback)");
    for stream in listener.incoming() {
        if let Ok(stream) = stream { handle(stream, &report, &config); }
    }
}
