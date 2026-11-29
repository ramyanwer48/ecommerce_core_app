import 'package:flutter/material.dart';
import 'package:blue_thermal_printer/blue_thermal_printer.dart';
import '../localization/locale_cubit.dart';
import '../services/thermal_printer_service.dart';

typedef _ProductMap = Map<String, dynamic>;

void showPrinterBottomSheet({
  required BuildContext context,
  required String orderNumber,
  required String customerName,
  required String phone,
  required String address,
  required double subtotal,
  required double discountAmount,
  required double totalAmount,
  required String paymentMethod,
  required List<_ProductMap> products,
}) {
  final bool isArabic = context.isArabicRead;
  final printerService = ThermalPrinterService();
  List<BluetoothDevice> devices = [];
  bool isLoading = true;
  String? connectingDeviceAddress;

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (BuildContext modalContext, StateSetter setState) {
          if (isLoading && devices.isEmpty) {
            printerService.getBondedDevices().then((fetchedDevices) {
              if (sheetContext.mounted) {
                setState(() {
                  devices = fetchedDevices;
                  isLoading = false;
                });
              }
            });
          }

          return Directionality(
            textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isArabic
                        ? 'اختر طابعة الفواتير (Bluetooth)'
                        : 'Select Receipt Printer (Bluetooth)',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'Cairo',
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (isLoading)
                    const Center(child: CircularProgressIndicator())
                  else if (devices.isEmpty)
                    Text(
                      isArabic
                          ? 'لم يتم العثور على طابعات مقترنة.'
                          : 'No paired printers found.',
                      style: const TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                      ),
                    )
                  else
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: devices.length,
                      separatorBuilder: (context, index) => const Divider(),
                      itemBuilder: (context, index) {
                        final device = devices[index];
                        bool isThisDeviceConnecting =
                            connectingDeviceAddress == device.address;

                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: Colors.blue.shade50,
                            child: const Icon(
                              Icons.print_rounded,
                              color: Colors.blue,
                            ),
                          ),
                          title: Text(
                            device.name ??
                                (isArabic
                                    ? 'طابعة غير معروفة'
                                    : 'Unknown Printer'),
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Text(device.address ?? ''),
                          trailing: isThisDeviceConnecting
                              ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          )
                              : const Icon(
                            Icons.bluetooth_connected,
                            color: Colors.green,
                          ),
                          onTap: connectingDeviceAddress != null
                              ? null
                              : () async {
                            setState(() {
                              connectingDeviceAddress = device.address;
                            });
                            try {
                              await printerService
                                  .connectToPrinter(device);

                              await printerService.printOrderReceipt(
                                orderNumber: orderNumber,
                                customerName: customerName,
                                phone: phone,
                                address: address,
                                subtotal: subtotal,
                                discountAmount: discountAmount,
                                totalAmount: totalAmount,
                                paymentMethod: paymentMethod,
                                products: products,
                              );

                              await printerService.disconnectPrinter();
                              if (context.mounted) {
                                ScaffoldMessenger.of(context)
                                    .showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      isArabic
                                          ? 'تمت الطباعة بنجاح! 🖨️'
                                          : 'Printed successfully! 🖨️',
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                      ),
                                    ),
                                    backgroundColor: Colors.green,
                                  ),
                                );
                              }
                              if (sheetContext.mounted) {
                                Navigator.pop(sheetContext);
                              }
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context)
                                    .showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      isArabic
                                          ? 'خطأ: ${e.toString()}'
                                          : 'Error: ${e.toString()}',
                                      style: const TextStyle(
                                        fontFamily: 'Cairo',
                                      ),
                                    ),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                              }
                            } finally {
                              if (sheetContext.mounted) {
                                setState(() {
                                  connectingDeviceAddress = null;
                                });
                              }
                            }
                          },
                        );
                      },
                    ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}