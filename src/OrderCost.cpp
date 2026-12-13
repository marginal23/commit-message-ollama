/*******************************************
 * Автор:   Сатин Владимир                 *
 * Группа:  ПИ-261                         *
 * Задание: Сообщение коммита с локальной  *
 *          моделью (учебная программа)    *
 * Вариант: 10                             *
 *******************************************/
#include <iostream>

using namespace std;

int main() {
  double unitPrice;
  int itemCount;
  double discountPercent;
  double percentBase = 100.0;
  double totalCost;
  double discountAmount;
  double finalCost;

  // Input block
  cout << "Unit price: ";
  cin >> unitPrice;
  cout << "Item count: ";
  cin >> itemCount;
  cout << "Discount, %: ";
  cin >> discountPercent;

  // Calculation block
  totalCost = unitPrice * itemCount;
  discountAmount = totalCost * discountPercent / percentBase;
  finalCost = totalCost - discountAmount;

  // Output block
  cout << "Total cost: " << totalCost
       << "\nDiscount: " << discountAmount
       << "\nFinal cost: " << finalCost;

  return 0;
}
