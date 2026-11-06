// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:babli_fashion/domain/order/entities/order_status.dart';

class OrderStatusModel {
  final String title;
  final bool done;
  final Timestamp createdDate;

  OrderStatusModel({
    required this.title,
    required this.done,
    required this.createdDate
  });


  factory OrderStatusModel.fromMap(Map<String, dynamic> map) {
    var createdDate = map['createdDate'];
    return OrderStatusModel(
      title: (map['title'] ?? '').toString(),
      done: map['done'] == true,
      createdDate: createdDate is Timestamp ? createdDate : Timestamp.now()
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'title': title,
      'done': done,
      'createdDate': createdDate,
    };
  }
}

extension OrderStatusXModel on OrderStatusModel {
  OrderStatusEntity toEntity() {
    return OrderStatusEntity(
      createdDate: createdDate,
      done: done,
      title: title
    );
  }
}

extension OrderStatusXEntity on OrderStatusEntity {
  OrderStatusModel fromEntity() {
    return OrderStatusModel(
      createdDate: createdDate,
      done: done,
      title: title
    );
  }
}
