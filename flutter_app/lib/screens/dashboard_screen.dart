import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:provider/provider.dart';

import '../models/dashboard_status.dart';
import '../services/equity_data_provider.dart';
import '../services/state_provider.dart';
import '../widgets/equity_chart.dart';
import '../widgets/parameter_panel.dart';

/// Read-only dashboard for the oculus-lite paper trader.
///
/// The original companion screen had login, live kill-switch, order ticket,
/// champion ensembles and risk-rule tabs. Those are private-engine features;
/// this screen keeps only equity, positions, recent fills and parameters.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isLoading = context.select<OculusState, bool>((s) => s.isLoading);
    final hasStatus = context.select<OculusState, bool>((s) => s.status != null);
    final error = context.select<OculusState, String?>((s) => s.error);

    if (isLoading && !hasStatus) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!hasStatus) {
      return Scaffold(
        appBar: AppBar(title: const Text('oculus-lite')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Paper API unavailable: ${error ?? 'unknown error'}'),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () => context.read<OculusState>().refresh(),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('oculus-lite'),
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Equity', icon: Icon(Icons.show_chart)),
              Tab(text: 'Positions', icon: Icon(Icons.account_balance_wallet_outlined)),
              Tab(text: 'Fills', icon: Icon(Icons.receipt_long_outlined)),
              Tab(text: 'Parameters', icon: Icon(Icons.tune)),
            ],
          ),
        ),
        body: const TabBarView(
          children: [EquityTab(), PositionsTab(), FillsTab(), ParametersTab()],
        ),
      ),
    );
  }
}

String _money(double v) => '${v < 0 ? '-' : ''}\$${v.abs().toStringAsFixed(2)}';

class EquityTab extends StatelessWidget {
  const EquityTab({super.key});

  @override
  Widget build(BuildContext context) {
    final status = context.select<OculusState, DashboardStatus?>((s) => s.status);
    final curve = context.select<OculusState, Map<String, double>>((s) => s.equityCurve);
    final connected = context.select<OculusState, bool>((s) => s.isConnected);
    if (status == null) return const SizedBox.shrink();

    final items = <(String, String)>[
      ('Mode', status.mode),
      ('Symbol', status.symbol ?? 'SYNTH'),
      ('Active positions', '${status.activePositions}'),
      ('Daily PnL', status.dailyPnl == null ? 'Unknown' : _money(status.dailyPnl!)),
      ('Paper API', connected ? 'Connected' : 'Disconnected'),
    ];

    return RefreshIndicator(
      onRefresh: () => context.read<OculusState>().refresh(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Semantics(
            sortKey: const OrdinalSortKey(1),
            label: 'Current equity ${_money(status.equity)}',
            excludeSemantics: true,
            child: Text('Equity: ${_money(status.equity)}',
                style: Theme.of(context).textTheme.headlineMedium),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 300,
            child: RepaintBoundary(
              child: EquityChart(provider: JsonEquityCurve(curve)),
            ),
          ),
          const SizedBox(height: 16),
          for (final (i, (label, value)) in items.indexed)
            Semantics(
              sortKey: OrdinalSortKey(i + 2.0),
              label: '$label $value',
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [Text(label), Text(value)],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class PositionsTab extends StatelessWidget {
  const PositionsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final positions = context.select<OculusState, List<Map<String, dynamic>>>((s) => s.positions);
    if (positions.isEmpty) {
      return const Center(child: Text('No open positions in this paper run'));
    }
    return RefreshIndicator(
      onRefresh: () => context.read<OculusState>().refresh(),
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: positions.length,
        itemBuilder: (context, index) {
          final row = positions[index];
          return Card(
            child: ListTile(
              leading: Text((row['symbol'] ?? 'SYNTH').toString()),
              title: Text((row['side'] ?? 'FLAT').toString()),
              subtitle: Text('qty ${row['qty'] ?? 0} · avg ${row['avg_price'] ?? 0}'),
              trailing: Text(_money((row['unrealized'] as num?)?.toDouble() ?? 0.0)),
            ),
          );
        },
      ),
    );
  }
}

/// Fills from the lite engine's paper client, newest first.
class FillsTab extends StatelessWidget {
  const FillsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final fills = context.select<OculusState, List<Map<String, dynamic>>>((s) => s.fills);
    if (fills.isEmpty) {
      return const Center(child: Text('No fills in this paper run'));
    }
    final newestFirst = fills.reversed.toList(growable: false);
    return RefreshIndicator(
      onRefresh: () => context.read<OculusState>().refresh(),
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: newestFirst.length,
        itemBuilder: (context, index) {
          final fill = newestFirst[index];
          final qty = (fill['qty'] as num?)?.toDouble() ?? 0.0;
          final price = (fill['price'] as num?)?.toDouble() ?? 0.0;
          return Semantics(
            sortKey: OrdinalSortKey(index.toDouble()),
            label: 'Fill ${fill['side']} $qty at $price',
            excludeSemantics: true,
            child: Card(
              child: ListTile(
                title: Text('${fill['side'] ?? 'BUY'} · ${fill['symbol'] ?? 'SYNTH'}'),
                subtitle: Text('ts ${fill['ts'] ?? 0} · ${fill['liquidity'] ?? 'TAKER'}'),
                trailing: Text('$qty @ ${price.toStringAsFixed(4)}'),
              ),
            ),
          );
        },
      ),
    );
  }
}

class ParametersTab extends StatelessWidget {
  const ParametersTab({super.key});

  @override
  Widget build(BuildContext context) {
    final parameters = context.select<OculusState, List<Map<String, dynamic>>>((s) => s.parameters);
    return RefreshIndicator(
      onRefresh: () => context.read<OculusState>().refresh(),
      child: ParameterPanel(parameters: parameters),
    );
  }
}
