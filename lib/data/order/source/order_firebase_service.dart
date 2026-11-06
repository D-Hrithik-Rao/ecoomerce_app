import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dartz/dartz.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/add_to_cart_req.dart';
import '../models/order_registration_req.dart';

abstract class OrderFirebaseService {

  Future<Either> addToCart(AddToCartReq addToCartReq);
  Future<Either> getCartProducts();
  Future<Either> removeCartProduct(String id);
  Future<Either> orderRegistration(OrderRegistrationReq order);
  Future<Either> getOrders();
  
}

class OrderFirebaseServiceImpl extends OrderFirebaseService {


  @override
  Future<Either> addToCart(AddToCartReq addToCartReq) async {
    try {
      var user = FirebaseAuth.instance.currentUser;
      await FirebaseFirestore.instance.collection('Users')
      .doc(user!.uid)
      .collection('Cart').add(
        addToCartReq.toMap()
      );
      return const Right(
        'Add to cart was successfully'
      );
    } on FirebaseException catch(e){
      // The security rules refuse cart writes for deactivated accounts.
      if (e.code == 'permission-denied') {
        return const Left("Your account can't use the cart right now. Please contact support.");
      }
      return const Left(
        'Please try again.'
      );
    } catch(e){
      return const Left(
        'Please try again.'
      );
    }
  }
  
  @override
  Future<Either> getCartProducts() async {
    try {
      var user = FirebaseAuth.instance.currentUser;
      var returnedData = await FirebaseFirestore.instance.collection(
        'Users'
      ).doc(user!.uid).collection('Cart').get();
      
      List<Map> products = [];
      for(var item in returnedData.docs){
        var data = item.data();
        data.addAll({'id' : item.id});
        products.add(data);
      }
      return Right(products);
    } catch (e) {
      return const Left(
        'Please try again'
      );

    }
  }
  
  @override
  Future<Either> removeCartProduct(String id) async {
    try {
      var user = FirebaseAuth.instance.currentUser;
       await FirebaseFirestore.instance.collection(
        'Users'
      ).doc(user!.uid).collection('Cart').doc(
        id
      ).delete();
      return const Right('Product removed successfully');
    } catch (e) {
      return const Left(
        'Please try again'
      );

    }
  }
  
  @override
  Future<Either> orderRegistration(OrderRegistrationReq order) async {
     try {
      var user = FirebaseAuth.instance.currentUser;
       await FirebaseFirestore.instance.collection(
        'Users'
      ).doc(user!.uid).collection('Orders').add(
        order.toMap()
      );

      for (var item in order.products) {
        await FirebaseFirestore.instance.collection(
          'Users'
        ).doc(user.uid).collection('Cart').doc(item.id).delete();
      }

      return const Right('Order registered successfully');
    } on FirebaseException catch (e) {
      // The security rules refuse orders from restricted or deactivated accounts.
      if (e.code == 'permission-denied') {
        return const Left("Your account can't place orders right now. Please contact support.");
      }
      return const Left(
        'Please try again'
      );
    } catch (e) {
      return const Left(
        'Please try again'
      );

    }
  }
  
  @override
  Future<Either> getOrders() async {
     try {
      var user = FirebaseAuth.instance.currentUser;
      var returnedData = await FirebaseFirestore.instance.collection(
        "Users"
      ).doc(user!.uid).collection('Orders').get();
      // The document id is used as a fallback order code.
      return Right(returnedData.docs.map((e) => {...e.data(), 'orderId': e.id}).toList());
    } catch (e) {
      return const Left(
        'Please try again'
      );
    }
  }
  
}