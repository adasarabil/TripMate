import 'package:flutter/widgets.dart';

import '../../app/step22_routes.dart';
import 'add_expense_screen.dart';
import 'expenses_overview_screen.dart';
import 'expenses_tab.dart';
import 'profile_screen.dart';
import 'settle_up_screen.dart';

Widget expensesTripTab(String tripId) => ExpensesTab(tripId: tripId);

Widget addExpenseScreen(ExpenseFormArgs args) =>
    AddExpenseScreen(tripId: args.tripId, expenseId: args.expenseId);

Widget settleUpScreen(String tripId) => SettleUpScreen(tripId: tripId);

Widget profileTab() => const ProfileScreen();

Widget expensesOverviewTab() => const ExpensesOverviewScreen();
