import 'package:flutter/material.dart';

/// Icon + colour for each spending category, used across the app.
class CatStyle {
  final IconData icon;
  final Color color;
  const CatStyle(this.icon, this.color);
}

const Map<String, CatStyle> kCatStyles = {
  'Income': CatStyle(Icons.payments_rounded, Color(0xFF2E7D32)),
  'Rent': CatStyle(Icons.home_rounded, Color(0xFF5C6BC0)),
  'Groceries': CatStyle(Icons.shopping_cart_rounded, Color(0xFF43A047)),
  'Eating out': CatStyle(Icons.restaurant_rounded, Color(0xFFFB8C00)),
  'Transport': CatStyle(Icons.directions_bus_rounded, Color(0xFF1E88E5)),
  'Utilities': CatStyle(Icons.bolt_rounded, Color(0xFFFDD835)),
  'Phone & internet': CatStyle(Icons.wifi_rounded, Color(0xFF00ACC1)),
  'Health': CatStyle(Icons.local_hospital_rounded, Color(0xFFE53935)),
  'Shopping': CatStyle(Icons.shopping_bag_rounded, Color(0xFFD81B60)),
  'Entertainment': CatStyle(Icons.movie_rounded, Color(0xFF8E24AA)),
  'Subscriptions': CatStyle(Icons.subscriptions_rounded, Color(0xFF6D4C41)),
  'Travel': CatStyle(Icons.flight_rounded, Color(0xFF039BE5)),
  'Education': CatStyle(Icons.school_rounded, Color(0xFF3949AB)),
  'Remittance to India': CatStyle(Icons.currency_rupee_rounded, Color(0xFFF4511E)),
  'Loan repayment': CatStyle(Icons.account_balance_rounded, Color(0xFF546E7A)),
  'Savings / investment': CatStyle(Icons.savings_rounded, Color(0xFF00897B)),
  'Fees & charges': CatStyle(Icons.receipt_long_rounded, Color(0xFF757575)),
  'Other': CatStyle(Icons.more_horiz_rounded, Color(0xFF78909C)),
};

CatStyle catStyle(String category) =>
    kCatStyles[category] ?? const CatStyle(Icons.more_horiz_rounded, Color(0xFF78909C));

/// Round coloured icon badge for a category.
class CatIcon extends StatelessWidget {
  final String category;
  final double size;
  const CatIcon(this.category, {super.key, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final st = catStyle(category);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: st.color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(st.icon, color: st.color, size: size * 0.55),
    );
  }
}
