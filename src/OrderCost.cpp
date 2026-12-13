/*******************************************
 * Автор:   Сатин Владимир                 *
 * Группа:  ПИ-261                         *
 * Задание: Сообщение коммита с локальной  *
 *          моделью (учебная программа)    *
 * Вариант: 10                             *
 ******************************************/
#include <iostream>

using namespace std;

int main() {
  double unitPrice;
  int itemCount;
  double discountPercent;
  double percentBase = 100.0;
  double taxPercent = 20.0;
  double deliveryCost = 300.0;
  double totalCost;
  double discountAmount;
  double taxAmount;
  double finalCost;

  // Input block
  cout << "Unit price: ";
  cin >> unitPrice;
  cout << "Item count: ";
  cin >> itemCount;
  cout << "Discount, %: ";
  cin >> discountPercent;

  // Validation block
  if (unitPrice < 0.0 || itemCount < 0 || discountPercent < 0.0 || discountPercent > percentBase) {
    cout << "Error: values must be non-negative, discount at most 100%";
    return 1;
  }

  // Calculation block
  totalCost = unitPrice * itemCount;
  discountAmount = totalCost * discountPercent / percentBase;
  taxAmount = (totalCost - discountAmount) * taxPercent / percentBase;
  finalCost = totalCost - discountAmount + taxAmount + deliveryCost;

  // Output block
  cout << "Total cost: " << totalCost
       << "\nDiscount: " << discountAmount
       << "\nTax: " << taxAmount
       << "\nDelivery: " << deliveryCost
       << "\nFinal cost: " << finalCost;

  return 0;
}
